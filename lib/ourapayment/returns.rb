# frozen_string_literal: true

require 'openssl'
require_relative 'webhooks'

module OuraPayment
  module Returns
    DEFAULT_TOLERANCE_SECONDS = 600
    FIELDS = %w[payment_id status amount currency method reference timestamp].freeze

    module_function

    # Check the signed query parameters OuraPayment adds to your return_url (pass params or
    # request.query_parameters). The secret is your webhook secret. Only trust 'status' when this
    # returns true, and still let the webhook mark the order paid.
    def verify(params, secret, tolerance_seconds = DEFAULT_TOLERANCE_SECONDS)
      return false if secret.nil? || secret.empty?

      values = {}
      (FIELDS + ['signature']).each do |key|
        value = params[key] || params[key.to_sym]
        return false unless value.nil? || value.is_a?(String) # e.g. ?status[]=...

        values[key] = value
      end
      timestamp = Integer(values['timestamp'].to_s, exception: false)
      signature = values['signature'].to_s
      return false if timestamp.nil? || timestamp <= 0 || signature.empty?
      return false if (Time.now.to_i - timestamp).abs > tolerance_seconds

      canonical = FIELDS.map { |k| values[k].to_s }.join('|')
      Webhooks.secure_compare(OpenSSL::HMAC.hexdigest('SHA256', secret, canonical), signature)
    end
  end
end
