# The link-preview image (Aperçu) of a shared Activity or Planned route,
# rendered on first request and again only when its card's digest changes.
class SharePreview < ApplicationRecord
  belongs_to :record, polymorphic: true
  has_one_attached :image

  def self.image_for(card)
    preview = create_or_find_by!(record: card.record) { it.digest = card.digest }
    preview.refresh(card)
    preview.image
  end

  def refresh(card)
    return if image.attached? && digest == card.digest

    image.attach(io: StringIO.new(card.render), filename: "preview.png", content_type: "image/png")
    update!(digest: card.digest)
  end
end
