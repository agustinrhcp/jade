require 'spec_helper'
require 'tmpdir'
require 'fileutils'

require 'jade/import_candidates'

module Jade
  describe ImportCandidates do
    let(:root) { Dir.mktmpdir('jade-import-candidates-spec') }

    after { FileUtils.rm_rf(root) }

    def imports(kind, name)
      File.write(File.join(root, 'use.jd'), "module Use exposing (n)\n\ndef n -> Int\n  1\nend\n")

      ModuleLoader
        .load(root, 'use.jd')
        .then { [Diagnostics::MissingName[kind, name], it.get('Use'), it] }
        .then { ImportCandidates.from_missing_name(*it) }
        .map(&:to_s)
    end

    it 'finds the stdlib module that exposes a type' do
      expect(imports(:type, 'Dict')).to eql ['import Dict exposing (Dict)']
    end

    it 'finds the stdlib module a qualified name starts with' do
      expect(imports(:value, 'Show.show')).to eql ['import Show']
    end

    it 'names a module by the end of its path' do
      expect(imports(:type, 'Params.Params')).to eql ['import Decode.Params as Params']
    end

    it 'finds nothing for a name no module exposes' do
      expect(imports(:value, 'nope')).to be_empty
    end
  end
end
