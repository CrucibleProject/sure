require "test_helper"

class Holding::PortfolioSnapshotTest < ActiveSupport::TestCase
  include EntriesTestHelper
  setup do
    @account = accounts(:investment)
    @aapl = securities(:aapl)
    @msft = securities(:msft)
  end

  test "captures the most recent holding quantities for each security" do
    # Clear any existing data
    @account.holdings.destroy_all
    @account.entries.destroy_all

    # Create some trades to establish which securities are in the portfolio
    create_trade(@aapl, account: @account, qty: 10, price: 100, date: 5.days.ago)
    create_trade(@msft, account: @account, qty: 30, price: 200, date: 5.days.ago)

    # Create holdings for AAPL at different dates
    @account.holdings.create!(security: @aapl, date: 3.days.ago, qty: 10, price: 100, amount: 1000, currency: "USD")
    @account.holdings.create!(security: @aapl, date: 1.day.ago, qty: 20, price: 150, amount: 3000, currency: "USD")

    # Create holdings for MSFT at different dates
    @account.holdings.create!(security: @msft, date: 5.days.ago, qty: 30, price: 200, amount: 6000, currency: "USD")
    @account.holdings.create!(security: @msft, date: 2.days.ago, qty: 40, price: 250, amount: 10000, currency: "USD")

    snapshot = Holding::PortfolioSnapshot.new(@account)
    portfolio = snapshot.to_h

    assert_equal 2, portfolio.size
    assert_equal 20, portfolio[@aapl.id]
    assert_equal 40, portfolio[@msft.id]
  end

  test "uses explicit provider membership across price dates and removes closed positions" do
    @account.holdings.destroy_all
    @account.entries.destroy_all
    create_trade(@aapl, account: @account, qty: 10, price: 100, date: 5.days.ago)
    create_trade(@msft, account: @account, qty: 5, price: 200, date: 5.days.ago)

    item = @account.family.coinstats_items.create!(name: "CoinStats", api_key: "test-key")
    provider = item.coinstats_accounts.create!(name: "Provider", currency: "USD")
    link = AccountProvider.create!(account: @account, provider: provider)
    older = @account.holdings.create!(security: @aapl, date: 3.days.ago, qty: 10, price: 100,
      amount: 1000, currency: "USD", account_provider: link)
    newer = @account.holdings.create!(security: @msft, date: Date.current, qty: 5, price: 200,
      amount: 1000, currency: "USD", account_provider: link)
    link.update!(current_holdings_ids: [ older.id, newer.id ])

    assert_equal({ @aapl.id => 10, @msft.id => 5 }, Holding::PortfolioSnapshot.new(@account).to_h)
    assert_equal [ older.id, newer.id ].sort, @account.current_holdings.pluck(:id).sort
    assert_equal 3.days.ago.to_date, older.reload.date

    link.update!(current_holdings_ids: [ newer.id ])
    assert_equal({ @aapl.id => 0, @msft.id => 5 }, Holding::PortfolioSnapshot.new(@account).to_h)
    assert_equal [ newer.id ], @account.current_holdings.pluck(:id)

    link.update!(current_holdings_ids: [])
    assert_empty @account.current_holdings
    assert_equal({ @aapl.id => 0, @msft.id => 0 }, Holding::PortfolioSnapshot.new(@account).to_h)
  end

  test "includes securities from trades with zero quantities when no holdings exist" do
    # Clear any existing data
    @account.holdings.destroy_all
    @account.entries.destroy_all

    # Create a trade to establish AAPL is in the portfolio
    create_trade(@aapl, account: @account, qty: 10, price: 100, date: 5.days.ago)

    snapshot = Holding::PortfolioSnapshot.new(@account)
    portfolio = snapshot.to_h

    assert_equal 1, portfolio.size
    assert_equal 0, portfolio[@aapl.id]
  end

  test "prefers the latest provider snapshot over newer calculated holdings" do
    @account.holdings.destroy_all
    @account.entries.destroy_all

    create_trade(@aapl, account: @account, qty: 10, price: 100, date: 5.days.ago)
    create_trade(@msft, account: @account, qty: 5, price: 200, date: 5.days.ago)

    coinstats_item = @account.family.coinstats_items.create!(name: "CoinStats", api_key: "test-key")
    coinstats_account = coinstats_item.coinstats_accounts.create!(name: "Provider", currency: "USD")
    account_provider = AccountProvider.create!(account: @account, provider: coinstats_account)

    @account.holdings.create!(
      security: @aapl,
      date: 1.day.ago,
      qty: 10,
      price: 100,
      amount: 1000,
      currency: "USD",
      account_provider: account_provider
    )

    @account.holdings.create!(
      security: @msft,
      date: Date.current,
      qty: 5,
      price: 200,
      amount: 1000,
      currency: "USD"
    )

    portfolio = Holding::PortfolioSnapshot.new(@account).to_h

    assert_equal 2, portfolio.size
    assert_equal 10, portfolio[@aapl.id]
    assert_equal 0, portfolio[@msft.id]
  end
end
