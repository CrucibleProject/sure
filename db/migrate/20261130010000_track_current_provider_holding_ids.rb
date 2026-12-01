class TrackCurrentProviderHoldingIds < ActiveRecord::Migration[8.1]
  def change
    add_column :account_providers, :current_holdings_ids, :uuid, array: true
  end
end
