# The Aperçu of a share page: its card for the page's og:* tags and the
# preview image, served under the same token and access rules as the page.
module LinkPreview
  extend ActiveSupport::Concern

  included do
    helper_method :link_preview_card
  end

  def preview
    image = SharePreview.image_for(link_preview_card)
    expires_in 10.minutes, public: true
    send_data image.download, type: "image/png", disposition: "inline"
  end

  private

  def link_preview_card
    @link_preview_card ||= SharePreview::Card.new(shared_record)
  end
end
