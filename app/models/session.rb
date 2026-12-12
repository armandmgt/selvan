class Session < ApplicationRecord
  include ServiceAccountSession
  include NativeApiSession
  include AssistantSession

  enum :kind, %i[browser service_account assistant].index_by(&:itself)

  # Optional because service accounts authenticate by token and have no person behind them;
  # ServiceAccountSession restores the presence requirement for every other kind.
  belongs_to :user, optional: true
end
