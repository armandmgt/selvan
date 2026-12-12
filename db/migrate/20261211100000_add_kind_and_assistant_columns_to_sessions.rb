class AddKindAndAssistantColumnsToSessions < ActiveRecord::Migration[8.1]
  def up
    add_column :sessions, :kind, :string, null: false, default: "browser"
    execute "UPDATE sessions SET kind = 'service_account' WHERE service_account"
    remove_column :sessions, :service_account

    add_column :sessions, :oauth_client_id, :string
    add_column :sessions, :client_name, :string
    add_column :sessions, :scopes, :string, array: true, null: false, default: []
    add_column :sessions, :refresh_generation, :integer, null: false, default: 0
    add_column :sessions, :last_used_at, :datetime
  end

  def down
    remove_column :sessions, :last_used_at
    remove_column :sessions, :refresh_generation
    remove_column :sessions, :scopes
    remove_column :sessions, :client_name
    remove_column :sessions, :oauth_client_id

    add_column :sessions, :service_account, :boolean, null: false, default: false
    execute "UPDATE sessions SET service_account = (kind = 'service_account')"
    execute "DELETE FROM sessions WHERE kind = 'assistant'"
    remove_column :sessions, :kind
  end
end
