require "resolv"

# An assistant's Client ID Metadata Document (CIMD): its client_id is an https URL serving the
# JSON that names it and lists its redirect URIs. Anyone can make the server fetch any URL
# through /authorize, so the fetch only reaches public addresses, pins the connection to the
# address it checked, and follows no redirects.
module Oauth
  class ClientMetadata
    class Invalid < StandardError; end

    TIMEOUT = 3.seconds
    MAX_BODY_SIZE = 5.kilobytes
    CACHE_TTL = 1.hour
    LOOPBACK_HOSTS = %w[localhost 127.0.0.1].freeze
    # Unspecified, carrier-grade NAT and multicast: not covered by IPAddr#private?.
    RESERVED = %w[0.0.0.0/8 100.64.0.0/10 224.0.0.0/3 ::/128 ff00::/8].map { IPAddr.new(it) }.freeze

    class_attribute :resolver, default: ->(host) { Resolv.getaddresses(host) }

    attr_reader :client_id, :client_name, :redirect_uris

    def self.fetch(client_id)
      attributes = Rails.cache.fetch([ "oauth/client_metadata", client_id ], expires_in: CACHE_TTL) do
        validate(client_id, Fetch.new(client_id).document)
      end
      new(**attributes)
    end

    def self.validate(client_id, document)
      raise Invalid, "client_id in the document doesn't match its URL" unless document["client_id"] == client_id

      client_name = document["client_name"]
      redirect_uris = document["redirect_uris"]
      raise Invalid, "client_name is missing" unless client_name.is_a?(String) && client_name.present?
      unless redirect_uris.is_a?(Array) && redirect_uris.any? && redirect_uris.all?(String)
        raise Invalid, "redirect_uris is missing"
      end

      { client_id:, client_name:, redirect_uris: }
    end

    def initialize(client_id:, client_name:, redirect_uris:)
      @client_id = client_id
      @client_name = client_name
      @redirect_uris = redirect_uris
    end

    def host
      URI(client_id).host
    end

    # Exact match, except that a native app listening on loopback picks its port at run time
    # (RFC 8252 §7.3), so a loopback URI matches on any port.
    def redirect_uri_allowed?(redirect_uri)
      return false if redirect_uri.blank?
      return true if redirect_uris.include?(redirect_uri)

      requested = loopback_uri(redirect_uri)
      requested.present? && redirect_uris.any? { loopback_uri(it) == requested }
    end

    class Fetch
      def initialize(client_id)
        @uri = parse(client_id)
      end

      def document
        body = +""
        http.request(Net::HTTP::Get.new(@uri, "Accept" => "application/json")) do |response|
          raise Invalid, "the client metadata answered #{response.code}" unless response.is_a?(Net::HTTPOK)

          response.read_body do |chunk|
            body << chunk
            raise Invalid, "the client metadata is over #{MAX_BODY_SIZE} bytes" if body.bytesize > MAX_BODY_SIZE
          end
        end
        JSON.parse(body).tap { raise Invalid, "the client metadata isn't a JSON object" unless it.is_a?(Hash) }
      rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, IOError
        raise Invalid, "the client metadata couldn't be fetched"
      rescue JSON::ParserError
        raise Invalid, "the client metadata isn't JSON"
      end

      private
        def parse(client_id)
          uri = URI(client_id.to_s)
          raise Invalid, "client_id must be an https URL" unless uri.is_a?(URI::HTTPS) && uri.host.present?
          raise Invalid, "client_id must have a path" if uri.path.blank? || uri.path == "/"
          raise Invalid, "client_id can't carry credentials or a fragment" if uri.userinfo || uri.fragment

          uri
        rescue URI::InvalidURIError
          raise Invalid, "client_id must be an https URL"
        end

        def http
          Net::HTTP.new(@uri.host, @uri.port).tap do |http|
            http.use_ssl = true
            http.ipaddr = public_address
            http.open_timeout = http.read_timeout = http.write_timeout = http.ssl_timeout = TIMEOUT
            http.max_retries = 0
          end
        end

        # Every address the name resolves to must be public, or a rebinding resolver could
        # hand the connection a private one; the connection then goes to the first.
        def public_address
          addresses = ClientMetadata.resolver.call(@uri.host).map { IPAddr.new(it) }
          raise Invalid, "the client metadata host doesn't resolve" if addresses.empty?
          raise Invalid, "the client metadata host isn't public" unless addresses.all? { public?(it) }

          addresses.first.to_s
        rescue IPAddr::InvalidAddressError
          raise Invalid, "the client metadata host doesn't resolve"
        end

        def public?(address)
          address = address.native
          !(address.private? || address.loopback? || address.link_local? || RESERVED.any? { it.include?(address) })
        end
    end

    private
      def loopback_uri(uri)
        parsed = URI(uri)
        return unless parsed.scheme == "http" && parsed.host.in?(LOOPBACK_HOSTS)

        [ parsed.host, parsed.path, parsed.query ]
      rescue URI::InvalidURIError
        nil
      end
  end
end
