# frozen_string_literal: true

require 'openssl'
require 'json'
require_relative 'errors'

module Oura
  module Webhooks
    DEFAULT_TOLERANCE_SECONDS = 300

    module_function

    # Returns true only if the signature is valid AND fresh. Constant-time
    # comparison, rejects timestamps outside the tolerance window. Fails closed.
    # +payload+ must be the raw request body.
    def verify(payload, signature_header, secret, tolerance_seconds = DEFAULT_TOLERANCE_SECONDS)
      return false if payload.nil? || payload.empty?
      return false if signature_header.nil? || signature_header.empty?
      return false if secret.nil? || secret.empty?

      parts = parse_header(signature_header)
      timestamp = Integer(parts['t'], exception: false)
      presented = parts['v1'].to_s
      return false if timestamp.nil? || timestamp.zero? || presented.empty?

      return false if (Time.now.to_i - timestamp).abs > tolerance_seconds

      expected = OpenSSL::HMAC.hexdigest('SHA256', secret, "#{timestamp}.#{payload}")
      secure_compare(expected, presented)
    end

    # Verify and parse a webhook. Raises Oura::Error on failure.
    def construct_event(payload, signature_header, secret, tolerance_seconds = DEFAULT_TOLERANCE_SECONDS)
      unless verify(payload, signature_header, secret, tolerance_seconds)
        raise Oura::Error.new('INVALID_SIGNATURE', 'Webhook signature verification failed', 400)
      end

      JSON.parse(payload)
    end

    def parse_header(header)
      parts = {}
      header.split(',').each do |segment|
        key, value = segment.split('=', 2)
        parts[key.strip] = value.strip if key && value
      end
      parts
    end

    # Constant-time string comparison (classic Rack implementation).
    def secure_compare(a, b)
      return false unless a.bytesize == b.bytesize

      l = a.unpack('C*')
      res = 0
      b.each_byte { |byte| res |= byte ^ l.shift }
      res.zero?
    end
  end
end
