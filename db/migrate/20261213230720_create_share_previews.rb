class CreateSharePreviews < ActiveRecord::Migration[8.1]
  def change
    create_table :share_previews do |t|
      t.references :record, polymorphic: true, null: false, index: { unique: true }
      t.string :digest, null: false
      t.timestamps
    end
  end
end
