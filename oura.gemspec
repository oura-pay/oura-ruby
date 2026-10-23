# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name          = 'oura'
  spec.version       = '0.1.0'
  spec.summary       = 'Official Oura payment gateway SDK for Ruby'
  spec.description    = 'Server-side Ruby client for the Oura unified payment gateway.'
  spec.authors       = ['Oura']
  spec.license       = 'MIT'
  spec.files         = Dir['lib/**/*.rb']
  spec.require_paths = ['lib']
  spec.required_ruby_version = '>= 2.6'
end
