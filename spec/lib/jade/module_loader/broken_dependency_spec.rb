require 'spec_helper'
require 'tmpdir'
require 'fileutils'

require 'jade'
require 'jade/module_loader'

module Jade
  describe ModuleLoader, 'a module whose dependency failed to compile' do
    let(:project) { Dir.mktmpdir('jade-cascade-spec') }

    after { FileUtils.rm_rf(project) }

    def write(name, body)
      File.write(File.join(project, "#{name}.jd"), body)
    end

    subject(:diagnostics) do
      ModuleLoader
        .load(project, 'user.jd', tolerant: true)
        .modules
        .values
        .reject { it.diagnostics.items.empty? }
        .to_h { [it.name, it.diagnostics.items.map(&:message).join(' ')] }
    end

    before do
      write('broken', <<~JADE)
        module Broken exposing (value)

        def value -> Int
          "not an int"
        end
      JADE

      write('fine', <<~JADE)
        module Fine exposing (one)

        def one -> Int
          1
        end
      JADE

      write('user', <<~JADE)
        module User exposing (go)

        import Fine
        import Broken


        def go -> Int
          Broken.value + Fine.one
        end
      JADE
    end

    it 'reports the error in the module that has it' do
      expect(diagnostics['Broken']).to include('should be Int')
    end

    it 'says why the dependent was not checked, rather than crashing' do
      expect(diagnostics['User']).to include('Not checked: Broken failed to compile')
    end

    it 'points at the import that failed' do
      primary = ModuleLoader
        .load(project, 'user.jd', tolerant: true)
        .modules['User']
        .diagnostics
        .items
        .first
        .primary

      expect(primary.source.text.byteslice(primary.span)).to eq 'import Broken'
    end

    it 'does not attribute the dependency error to the dependent' do
      expect(diagnostics['User']).to_not include('should be Int')
    end

    context 'two modules broken independently' do
      before do
        write('also_broken', <<~JADE)
          module AlsoBroken exposing (other)

          def other -> Int
            True
          end
        JADE

        write('user', <<~JADE)
          module User exposing (go)

          import AlsoBroken
          import Broken


          def go -> Int
            Broken.value + AlsoBroken.other
          end
        JADE
      end

      it 'reports both roots rather than stopping at the first' do
        expect(diagnostics.keys).to include('Broken', 'AlsoBroken')
      end
    end

    context 'when the broken module implements an interface it does not own' do
      before do
        write('shape', <<~JADE)
          module Shape exposing (Shape(..))

          struct Shape = {
            size: Int
          }
        JADE

        write('sized', <<~JADE)
          module Sized exposing (Sized, size)

          interface Sized(a) with
            size : a -> Int
          end
        JADE

        write('broken', <<~JADE)
          module Broken exposing (one)

          import Shape exposing (Shape(..))
          import Sized exposing (Sized)


          implements Sized(Shape) with
            size: (s) -> { s.size }
          end


          def one -> Int
            1
          end
        JADE

        write('fine', <<~JADE)
          module Fine exposing (measure)

          import Shape exposing (Shape(..))
          import Sized


          def measure(s: Shape) -> Int
            Sized.size(s)
          end
        JADE

        write('user', <<~JADE)
          module User exposing (go)

          import Broken
          import Fine


          def go -> Int
            Broken.one
          end
        JADE
      end

      it 'refuses the implementation, and does not lend it to a module that calls it' do
        expect(diagnostics['Broken']).to include('only the owner of the interface or the type')
        expect(diagnostics['Fine']).to include('No implementation of Sized.Sized for Shape')
      end
    end
  end
end
