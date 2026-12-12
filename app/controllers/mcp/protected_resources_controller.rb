# RFC 9728 metadata for /mcp: where an assistant learns which authorization server to use.
class Mcp::ProtectedResourcesController < ActionController::API
  def show
    render json: Mcp::Server.resource_metadata
  end
end
