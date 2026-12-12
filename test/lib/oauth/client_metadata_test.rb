require "test_helper"

class Oauth::ClientMetadataTest < ActiveSupport::TestCase
  CLIENT_ID = "https://assistant.example/oauth/client.json"

  setup { stub_client_dns }
  teardown { restore_client_dns }

  test "fetches the client's name and redirect URIs" do
    stub_client_metadata(CLIENT_ID, redirect_uris: [ "https://assistant.example/callback" ])

    client = Oauth::ClientMetadata.fetch(CLIENT_ID)

    assert_equal "Assistant de test", client.client_name
    assert_equal [ "https://assistant.example/callback" ], client.redirect_uris
    assert_equal "assistant.example", client.host
  end

  test "refuses a client_id that isn't https" do
    assert_refused "http://assistant.example/oauth/client.json"
  end

  test "refuses a client_id without a path" do
    assert_refused "https://assistant.example"
  end

  test "refuses a host that resolves to a private, loopback or link-local address" do
    %w[10.0.0.5 192.168.1.1 127.0.0.1 169.254.169.254 ::1 fd00::1 fe80::1 ::ffff:127.0.0.1 0.0.0.0].each do |address|
      Oauth::ClientMetadata.resolver = ->(_host) { [ "93.184.216.34", address ] }
      stub_client_metadata(CLIENT_ID)

      assert_refused CLIENT_ID, message: address
    end
  end

  test "refuses a host that doesn't resolve" do
    Oauth::ClientMetadata.resolver = ->(_host) { [] }

    assert_refused CLIENT_ID
  end

  test "refuses a redirect instead of following it" do
    stub_request(:get, CLIENT_ID).to_return(status: 302, headers: { "Location" => "https://elsewhere.example/client.json" })

    assert_refused CLIENT_ID
  end

  test "refuses an oversized body" do
    body = { client_id: CLIENT_ID, client_name: "x" * 6.kilobytes, redirect_uris: [ "https://assistant.example/cb" ] }.to_json
    stub_request(:get, CLIENT_ID).to_return(status: 200, body: body, headers: { "Content-Type" => "application/json" })

    assert_refused CLIENT_ID
  end

  test "refuses a timeout" do
    stub_request(:get, CLIENT_ID).to_timeout

    assert_refused CLIENT_ID
  end

  test "refuses a document whose client_id isn't its URL" do
    stub_client_metadata(CLIENT_ID, client_id: "https://other.example/oauth/client.json")

    assert_refused CLIENT_ID
  end

  test "refuses a document without a name or redirect URIs" do
    stub_request(:get, CLIENT_ID).to_return(status: 200, body: { client_id: CLIENT_ID }.to_json)

    assert_refused CLIENT_ID
  end

  test "refuses a body that isn't JSON" do
    stub_request(:get, CLIENT_ID).to_return(status: 200, body: "<html></html>")

    assert_refused CLIENT_ID
  end

  test "the document is cached for an hour" do
    with_memory_cache do
      request = stub_client_metadata(CLIENT_ID)

      2.times { Oauth::ClientMetadata.fetch(CLIENT_ID) }
      assert_requested request, times: 1

      travel 61.minutes do
        Oauth::ClientMetadata.fetch(CLIENT_ID)
      end
      assert_requested request, times: 2
    end
  end

  test "a refused document isn't cached" do
    with_memory_cache do
      stub_request(:get, CLIENT_ID).to_timeout.then.to_return(status: 200, body: client_metadata_document(CLIENT_ID).to_json)

      assert_refused CLIENT_ID
      assert_equal "Assistant de test", Oauth::ClientMetadata.fetch(CLIENT_ID).client_name
    end
  end

  test "redirect URIs match exactly" do
    client = client_with(redirect_uris: [ "https://assistant.example/callback" ])

    assert client.redirect_uri_allowed?("https://assistant.example/callback")
    assert_not client.redirect_uri_allowed?("https://assistant.example/callback/")
    assert_not client.redirect_uri_allowed?("https://assistant.example/callback?x=1")
    assert_not client.redirect_uri_allowed?("https://evil.example/callback")
    assert_not client.redirect_uri_allowed?(nil)
  end

  test "a loopback redirect URI matches on any port" do
    client = client_with(redirect_uris: [ "http://localhost/callback", "http://127.0.0.1:3333/callback" ])

    assert client.redirect_uri_allowed?("http://localhost:51234/callback")
    assert client.redirect_uri_allowed?("http://localhost/callback")
    assert client.redirect_uri_allowed?("http://127.0.0.1:6274/callback")
    assert_not client.redirect_uri_allowed?("http://localhost:51234/other")
    assert_not client.redirect_uri_allowed?("http://127.0.0.1:6274/callback?x=1")
    assert_not client.redirect_uri_allowed?("http://localhost.evil.example:51234/callback")
  end

  private
    def assert_refused(client_id, message: nil)
      assert_raises(Oauth::ClientMetadata::Invalid, *message) { Oauth::ClientMetadata.fetch(client_id) }
    end

    def client_with(redirect_uris:)
      Oauth::ClientMetadata.new(client_id: CLIENT_ID, client_name: "Assistant de test", redirect_uris: redirect_uris)
    end
end
