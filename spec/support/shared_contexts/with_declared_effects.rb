require 'tmpdir'

require 'jade'
require 'jade/module_loader'

module Jade
  RSpec.shared_context 'with a project that declares effects' do
    around { |example| Dir.mktmpdir { |dir| @root = dir and example.run } }

    let(:store) do
      <<~JADE
        module Store exposing (Box(..), Saves, fetch, put_twice, save)

        uses Kv with
          get as read : String -> Task(String, String),
          put as write : String -> Task(String, String),
          swap as (read, write) : String -> Task(String, String),
          raw : String -> Task(String, String)
        end


        struct Box = { v: String }


        interface Saves(a) with
          save : a -> Task(String, String)
        end


        implements Saves(Box) with
          save: (b) -> { put(b.v) }
        end


        def fetch(k: String) -> Task(String, String)
          get(k)
        end


        def put_twice(k: String) -> Task(String, String)
          _ <- put(k)

          put(k)
        end


        def swapped(k: String) -> Task(String, String)
          #{swapped_uses}

          swap(k)
        end


        def untagged(k: String) -> Task(String, String)
          uses Kv.raw

          raw(k)
        end
      JADE
    end

    let(:swapped_uses) { 'uses Store.read, Store.write' }

    def write(name, text)
      File.write(File.join(@root, "#{name}.jd"), text)
    end

    def load(**options)
      write('store', store)
      write('app', app)
      ModuleLoader.load(@root, 'app.jd', **options)
    end

    def diagnostics(name = 'App')
      load(tolerant: true)
        .get(name)
        .diagnostics
        .items
        .select(&:error?)
    end

    def messages(...)
      diagnostics(...).map(&:message)
    end

    def notes
      diagnostics.flat_map(&:annotations).map(&:message)
    end

    def app_with(uses, body, returns: 'Task(String, String)')
      <<~JADE
        module App exposing (go)

        import Store exposing (Box(..), fetch, put_twice, save)


        def go(k: String) -> #{returns}
          #{uses}

          #{body}
        end
      JADE
    end
  end
end
