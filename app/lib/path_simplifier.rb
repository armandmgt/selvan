# A path cut down to a point budget for a reader rather than a router: RouteSimplifier
# picks the points by shape, then each `[lng, lat, alt_m]` is rounded to about a metre.
class PathSimplifier
  COORDINATE_DECIMALS = 5

  def self.call(points, max_points:)
    RouteSimplifier.call(points, max_points:).map do |lng, lat, altitude|
      [ lng.round(COORDINATE_DECIMALS), lat.round(COORDINATE_DECIMALS), altitude&.round ]
    end
  end
end
