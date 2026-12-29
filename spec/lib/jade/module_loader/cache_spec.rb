require 'spec_helper'
require 'tmpdir'
require 'fileutils'

require 'jade'

module Jade
  describe ModuleLoader::Cache do
    let(:project) { Dir.mktmpdir('jade-cache-spec') }
    let(:src)     { File.join(project, 'src') }
    let(:cache)   { File.join(project, '.jade/cache') }
    let(:build)   { File.join(project, '.jade/build') }

    before { FileUtils.mkdir_p(src) }
    after  { FileUtils.rm_rf(project) }

    def write(name, body)
      path = File.join(src, "#{name}.jd")
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, body)
    end

    def compile
      ModuleLoader
        .load(src, 'root.jd', cache_dir: cache)
        .then { ModuleLoader.emit(it, path: build) }
    end

    def cache_mtimes
      Dir["#{cache}/**/*.entry"].sort.to_h { |f| [f, File.mtime(f)] }
    end

    let(:leaf) do
      <<~JADE
        module Leaf exposing (n)

        def n -> Int
          42
        end
      JADE
    end

    let(:root) do
      <<~JADE
        module Root exposing (m)

        import Leaf exposing (n)


        def m -> Int
          n
        end
      JADE
    end

    before do
      write('leaf', leaf)
      write('root', root)
    end

    it 'writes a .entry file per user module on first compile' do
      compile
      expect(Dir["#{cache}/**/*.entry"].map { File.basename(it) })
        .to contain_exactly('Leaf.entry', 'Root.entry')
    end

    it 'on a no-op rebuild, no cache file is rewritten' do
      compile
      before = cache_mtimes
      sleep 0.01
      compile
      expect(cache_mtimes).to eq(before)
    end

    it 'a private-body edit invalidates only the changed module' do
      compile
      before = cache_mtimes
      sleep 0.01

      write('leaf', leaf.sub('42', '43'))
      compile

      changed = cache_mtimes.reject { |f, m| before[f] == m }
      expect(changed.keys.map { File.basename(it) })
        .to contain_exactly('Leaf.entry')
    end

    it 'an interface change invalidates the module and its consumers' do
      compile
      before = cache_mtimes
      sleep 0.01

      bumped = <<~JADE
        module Leaf exposing (n, two)

        def n -> Int
          42
        end


        def two -> Int
          2
        end
      JADE
      write('leaf', bumped)
      compile

      changed = cache_mtimes.reject { |f, m| before[f] == m }
      expect(changed.keys.map { File.basename(it) })
        .to contain_exactly('Leaf.entry', 'Root.entry')
    end

    it 'a type changed two imports away recompiles a module that derives over it' do
      point = <<~JADE
        module Point exposing (Point(..))

        struct Point = {
          x: Int
        }
      JADE
      leaf = <<~JADE
        module Leaf exposing (make)

        import Point exposing (Point(..))


        def make(n: Int) -> Point
          Point(x: n)
        end
      JADE

      write('point', point)
      write('leaf', leaf)
      write_comparing_root
      compile

      write('point', point.sub('x: Int', 'x: Int -> Int'))
      write('leaf', leaf.sub('x: n', 'x: (m) -> { m + n }'))

      expect { compile }.to raise_error(CompilationError, /cannot be derived/)
    end

    def write_comparing_root
      write('root', <<~JADE)
        module Root exposing (same)

        import Leaf


        def same(n: Int) -> Bool
          Leaf.make(n) == Leaf.make(n)
        end
      JADE
    end

    it 'a private type changed in an import recompiles a module that derives over it' do
      leaf = <<~JADE
        module Leaf exposing (make)

        struct Point = {
          x: Int
        }


        def make(n: Int) -> Point
          Point(x: n)
        end
      JADE

      write('leaf', leaf)
      write_comparing_root
      compile

      write('leaf', leaf.sub('x: Int', 'x: Int -> Int').sub('x: n', 'x: (m) -> { m + n }'))

      expect { compile }.to raise_error(CompilationError, /cannot be derived/)
    end

    it 'an opaque union changed in an import recompiles a module that derives over it' do
      leaf = <<~JADE
        module Leaf exposing (Shape, make)

        type Shape
          = Circle(Int)
          | Dot


        def make(n: Int) -> Shape
          Circle(n)
        end
      JADE

      write('leaf', leaf)
      write_comparing_root
      compile

      write('leaf', leaf.sub('Circle(Int)', 'Circle(Int -> Int)').sub('Circle(n)', 'Circle((m) -> { m + n })'))

      expect { compile }.to raise_error(CompilationError, /cannot be derived/)
    end

    it "recompiles a caller when an implementation's function becomes a port" do
      leaf_with = ->(put) { <<~JADE }
        module Leaf exposing (Box(..), Saves, save)

        #{put}


        struct Box = { v: String }


        interface Saves(a) with
          save : a -> Task(String, String)
        end


        implements Saves(Box) with
          save: put
        end
      JADE

      write('leaf', leaf_with.(<<~JADE.chomp))
        def put(b: Box) -> Task(String, String)
          Task.succeed(b.v)
        end
      JADE
      write('root', <<~JADE)
        module Root exposing (m)

        import Leaf exposing (Box(..))


        def m -> Task(String, String)
          Leaf.save(Box("a"))
        end
      JADE
      compile
      before = cache_mtimes

      write('leaf', leaf_with.(<<~JADE.chomp))
        uses Kv with
          put : Box -> Task(String, String)
        end
      JADE
      compile

      cache_mtimes
        .reject { |file, mtime| before[file] == mtime }
        .keys
        .map { File.basename(it) }
        .then { expect(it).to contain_exactly('Leaf.entry', 'Root.entry') }
    end

    it 'recompiles a module that compares a type it only sees through another' do
      leaf_with = ->(implementation) { <<~JADE }
        module Leaf exposing (P, new_p)

        struct P = { v: Int }


        #{implementation}


        def new_p(n: Int) -> P
          P(n)
        end
      JADE

      write('leaf', leaf_with.(<<~JADE.chomp))
        implements Eq(P) with
          (==): (a, b) -> { a.v == b.v }
        end
      JADE
      write('mid', <<~JADE)
        module Mid exposing (mk)

        import Leaf exposing (P)


        def mk(n: Int) -> P
          Leaf.new_p(n)
        end
      JADE
      write('root', <<~JADE)
        module Root exposing (m)

        import Mid


        def m -> Bool
          Mid.mk(1) == Mid.mk(1)
        end
      JADE
      compile
      before = cache_mtimes

      write('leaf', leaf_with.('').gsub(/\n{4,}/, "\n\n\n"))
      compile

      expect(cache_mtimes.fetch(File.join(cache, 'Root.entry')))
        .not_to eq before.fetch(File.join(cache, 'Root.entry'))
    end

    it 'recompiles a caller when a generic function starts comparing' do
      leaf_with = ->(body) { <<~JADE }
        module Leaf exposing (same)

        def same(x: a) -> Bool
          #{body}
        end
      JADE

      write('leaf', leaf_with.('True'))
      write('root', <<~JADE)
        module Root exposing (m)

        import Leaf exposing (same)


        def m -> Bool
          same(1)
        end
      JADE
      compile
      before = cache_mtimes

      write('leaf', leaf_with.('x == x'))
      compile

      expect(cache_mtimes.fetch(File.join(cache, 'Root.entry')))
        .not_to eq before.fetch(File.join(cache, 'Root.entry'))
    end

    it 'an entry compiled fresh and one restored from cache produce the same generated Ruby' do
      compile
      first = File.read(File.join(build, 'root.rb'))

      FileUtils.rm_rf(build)
      compile
      second = File.read(File.join(build, 'root.rb'))

      expect(second).to eq(first)
    end

    describe '.read' do
      let(:entry) { Registry.entry('Test').with(source: Source.new(uri: 't.jd', text: 'x')) }

      it 'returns nil when no cache file exists' do
        expect(described_class.read(cache, 'Test', 'any-key')).to be_nil
      end

      it 'returns nil when the key does not match' do
        described_class.write(cache, 'Test', entry, 'key-a', 'digest-1')
        expect(described_class.read(cache, 'Test', 'key-b')).to be_nil
      end

      it 'returns [entry, interface_digest] when the key matches' do
        described_class.write(cache, 'Test', entry, 'key-a', 'digest-1')
        expect(described_class.read(cache, 'Test', 'key-a'))
          .to eq([entry, 'digest-1'])
      end
    end
  end
end
