# frozen_string_literal: true

Gem::Specification.new do |spec|
  spec.name          = 'ourapayment'
  spec.version       = '0.1.0'
  spec.summary       = 'Ruby SDK for OuraPayment: take eSewa, Khalti and Fonepay payments in Nepal'
  spec.description   = 'Server-side Ruby client for the OuraPayment API: payments, refunds, webhook and return-URL signature checks.'
  spec.authors       = ['OuraPayment']
  spec.email         = ['contact@ourapayment.com']
  spec.homepage      = 'https://docs.ourapayment.com/sdks/ruby/'
  spec.license       = 'MIT'
  spec.files         = Dir['lib/**/*.rb'] + %w[README.md LICENSE]
  spec.require_paths = ['lib']
  spec.required_ruby_version = '>= 2.6'
  spec.metadata = {
    'source_code_uri' => 'https://github.com/oura-pay/oura-ruby',
    'bug_tracker_uri' => 'https://github.com/oura-pay/oura-ruby/issues',
    'documentation_uri' => 'https://docs.ourapayment.com/sdks/ruby/',
    'rubygems_mfa_required' => 'true'
  }
end
