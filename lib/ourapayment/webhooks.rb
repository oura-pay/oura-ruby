# frozen_string_literal: true

require 'openssl'
require 'json'
require_relative 'errors'

module OuraPayment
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

      raw_timestamp, signatures = parse_header(signature_header)
      timestamp = Integer(raw_timestamp.to_s, exception: false)
      return false if timestamp.nil? || timestamp.zero? || signatures.empty?

      return false if (Time.now.to_i - timestamp).abs > tolerance_seconds

      expected = OpenSSL::HMAC.hexdigest('SHA256', secret, "#{timestamp}.#{payload}")
      signatures.any? { |sig| secure_compare(expected, sig) }
    end

    # Verify and parse a webhook. Raises OuraPayment::Error on failure.
    def construct_event(payload, signature_header, secret, tolerance_seconds = DEFAULT_TOLERANCE_SECONDS)
      unless verify(payload, signature_header, secret, tolerance_seconds)
        raise OuraPayment::Error.new('INVALID_SIGNATURE', 'Webhook signature verification failed', 400)
      end

      JSON.parse(payload)
    end

    # `t=<unix>,v1=<hex>[,v1=<hex>...]`: one v1 per secret while a secret is being rotated.
    def parse_header(header)
      timestamp = nil
      signatures = []
      header.split(',').each do |segment|
        key, value = segment.split('=', 2)
        next unless key && value

        key = key.strip
        value = value.strip
        if key == 't'
          timestamp = value
        elsif key == 'v1' && !value.empty?
          signatures << value
        end
      end
      [timestamp, signatures]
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
