# frozen_string_literal: true

module OuraPayment
  # Raised for every non-2xx API response and transport failure.
  class Error < StandardError
    attr_reader :code, :status, :details, :request_id

    def initialize(code, message, status, details = nil, request_id = nil)
      super(message)
      @code = code
      @status = status # HTTP status, or 0 for connection errors
      @details = details
      @request_id = request_id
    end
  end
end
