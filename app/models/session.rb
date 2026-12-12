class Session < ApplicationRecord
  include ServiceAccountSession
  include NativeApiSession
  include AssistantSession

  enum :kind, %i[browser service_account assistant].index_by(&:itself)

  # Optional because service accounts authenticate by token and have no person behind them;
  # ServiceAccountSession restores the presence requirement for every other kind.
  belongs_to :user, optional: true

  # What a rider sees and can revoke in Réglages: service accounts aren't theirs to manage.
  scope :listed, -> { where(kind: %i[browser assistant]).order(Arel.sql("coalesce(last_used_at, created_at) desc")) }

  def last_activity_at
    last_used_at || created_at
  end
end
