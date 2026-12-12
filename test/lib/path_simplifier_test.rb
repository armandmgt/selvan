require "test_helper"

class PathSimplifierTest < ActiveSupport::TestCase
  def winding_path(count)
    (0...count).map { |i| [ 2.3522 + (i * 0.0005), 48.8566 + (Math.sin(i / 20.0) * 0.01), 35.0 + (i % 50) ] }
  end

  test "keeps a path within its point budget" do
    assert_operator PathSimplifier.call(winding_path(5_000), max_points: 200).size, :<=, 200
    assert_operator PathSimplifier.call(winding_path(5_000), max_points: 1_000).size, :<=, 1_000
  end

  test "spends a larger budget on more points" do
    low = PathSimplifier.call(winding_path(5_000), max_points: 200)
    high = PathSimplifier.call(winding_path(5_000), max_points: 1_000)

    assert_operator high.size, :>, low.size
  end

  test "keeps both ends" do
    path = winding_path(5_000)
    simplified = PathSimplifier.call(path, max_points: 200)

    assert_equal [ path.first[0].round(5), path.first[1].round(5), path.first[2].round ], simplified.first
    assert_equal [ path.last[0].round(5), path.last[1].round(5), path.last[2].round ], simplified.last
  end

  test "rounds coordinates to 5 decimals and altitude to whole metres" do
    simplified = PathSimplifier.call([ [ 2.123456789, 48.987654321, 152.6 ], [ 2.2, 48.9, nil ] ], max_points: 200)

    assert_equal [ [ 2.12346, 48.98765, 153 ], [ 2.2, 48.9, nil ] ], simplified
    assert_kind_of Integer, simplified.first[2]
  end

  test "an empty path stays empty" do
    assert_equal [], PathSimplifier.call([], max_points: 200)
  end
end
