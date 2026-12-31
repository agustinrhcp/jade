require 'spec_helper'
require 'tmpdir'

require 'jade/cli/fmt'

module Jade
  module CLI
    describe Fmt do
      around { |example| Dir.mktmpdir { |dir| Dir.chdir(dir) { example.run } } }

      def write(body)
        "module A exposing (f)\n\ndef f -> Int\n#{body}\nend\n"
          .tap { File.write('a.jd', it) }
      end

      def exit_with(status)
        raise_error(SystemExit) { expect(it.status).to eql status }
      end

      it 'rewrites a file, comments included' do
        write("      # why\n  1")

        expect { Fmt.run(['-i', 'a.jd']) }.to output(/Formatted/).to_stderr
        expect(File.read('a.jd')).to include("\n  # why\n  1\nend\n")
      end

      [
        ['that would swallow code', "  # one\n  a + # why\n    1"],
        ['that would be dropped', "  # one\n  [\n    1,\n    # why\n  ]"],
        ['that ends a struct', "  1\nend\n\n\nstruct P = {\n  x: Int\n  # why\n}\n\n\ndef g -> Int\n  1"],
        ['that ends a branch', "  if x then\n    1\n    # why\n  else\n    2\n  end"],
        ['that ends a body', "  1\n  # why\nend\n\n\ndef g -> Int\n  1"],
        ['that would be lost the next time', "  # one\n  a +\n    # why\n    1"],
      ].each do |(reason, body)|
        it "leaves alone a file with a comment #{reason}" do
          text = write(body)

          expect { expect { Fmt.run(['-i', 'a.jd']) }.to exit_with(2) }
            .to output(/\Aa\.jd:\d+: formatting would lose the comment `# why`\n\z/)
            .to_stderr
          expect(File.read('a.jd')).to eql text
        end
      end

      it 'names the first line that would lose its comment' do
        write("  # one\n  x = [1,\n    # why\n  ]\n  y = [2,\n    # not\n  ]\n  # safe\n  x")

        expect { expect { Fmt.run(['a.jd']) }.to exit_with(2) }
          .to output(/\Aa\.jd:6:/).to_stderr
          .and output('').to_stdout
      end

      it 'leaves alone a file it would break' do
        text = write(<<~JADE.chomp.gsub(/^/, '  '))
          case x
          in GT then
            # why
            (b, a)
          else (a, b)
          end
        JADE

        expect { expect { Fmt.run(['-i', 'a.jd']) }.to exit_with(2) }
          .to output(/\Aa\.jd: formatting would break the code: /).to_stderr
        expect(File.read('a.jd')).to eql text
      end
    end
  end
end
