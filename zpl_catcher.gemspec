# frozen_string_literal: true

require_relative "lib/zpl_catcher/version"

Gem::Specification.new do |spec|
  spec.name = "zpl_catcher"
  spec.version = ZplCatcher::VERSION
  spec.authors = ["ZPL Catcher contributors"]

  spec.summary = "Virtual ZPL printer for development, testing, and preview."
  spec.description = "ZPL Catcher receives raw ZPL over TCP, stores jobs locally, renders labels via Labelary, and exposes a Sinatra dashboard."
  spec.homepage = "https://github.com/stefano/zpl_catcher"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"

  spec.files = Dir.chdir(__dir__) do
    Dir["{bin,config,lib,public,views}/**/*", "LICENSE.txt", "README.md"]
  end
  spec.bindir = "bin"
  spec.executables = ["zpl_catcher"]
  spec.require_paths = ["lib"]

  spec.add_dependency "rack", ">= 3.0"
  spec.add_dependency "rackup", ">= 2.0"
  spec.add_dependency "sinatra", ">= 4.0"
  spec.add_dependency "sqlite3", ">= 2.0"
  spec.add_dependency "webrick", ">= 1.8"

  spec.add_development_dependency "minitest", ">= 5.0"
  spec.add_development_dependency "rack-test", ">= 2.0"
  spec.add_development_dependency "rake", ">= 13.0"
end
