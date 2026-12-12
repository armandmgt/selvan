# Stands in for an assistant's CIMD document (its client_id URL) and the DNS answer for its
# host, so the authorization server's fetcher never leaves the test.
module OauthTestHelper
  PUBLIC_ADDRESS = "93.184.216.34"

  def stub_client_dns
    @original_resolver = Oauth::ClientMetadata.resolver
    Oauth::ClientMetadata.resolver = ->(_host) { [ PUBLIC_ADDRESS ] }
  end

  def restore_client_dns
    Oauth::ClientMetadata.resolver = @original_resolver
  end

  def client_metadata_document(client_id, **overrides)
    { client_id: client_id, client_name: "Assistant de test", redirect_uris: [ "https://assistant.example/callback" ],
      token_endpoint_auth_method: "none", **overrides }
  end

  def stub_client_metadata(client_id, **overrides)
    stub_request(:get, client_id).to_return(status: 200, body: client_metadata_document(client_id, **overrides).to_json,
                                            headers: { "Content-Type" => "application/json" })
  end

  def with_memory_cache
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    yield
  ensure
    Rails.cache = original
  end

  def pkce_challenge(verifier)
    Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
  end
end

ActiveSupport.on_load(:active_support_test_case) { include OauthTestHelper }
