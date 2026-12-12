# An OAuth error response (RFC 6749 §5.2): `code` is the standard `error` value.
module Oauth
  class Error < StandardError
    attr_reader :code

    def initialize(code, description)
      @code = code.to_s
      super(description)
    end

    def to_h
      { error: code, error_description: message }
    end
  end
end
