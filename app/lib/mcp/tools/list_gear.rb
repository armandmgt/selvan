module Mcp
  module Tools
    class ListGear < Mcp::Tool
      tool_name "list_gear"
      title "Gear"
      description <<~TEXT.squish
        The rider's gear (bikes and shoes), active first then by name, with the distance of every activity
        done with it and the sports it is picked for by default. A bike's components are its parts in
        service, tracked from their install date against a service interval; overdue means past it.
        Retired gear is left out unless include_retired is true. kind is one of #{Gear.kinds.keys.join(", ")};
        a component's kind is one of #{GearComponent.kinds.keys.join(", ")}, nickname set for custom ones.
      TEXT
      annotations read_only_hint: true, idempotent_hint: true, open_world_hint: false

      input_schema(
        type: "object",
        properties: { include_retired: { type: "boolean", default: false } },
        additionalProperties: false
      )

      component = {
        kind: { type: "string", enum: GearComponent.kinds.keys },
        nickname: nullable(type: "string"),
        installed_on: { type: "string", format: "date" },
        distance_since_install_m: { type: "number" },
        service_interval_m: { type: "integer" },
        overdue: { type: "boolean" }
      }
      gear = {
        id: { type: "integer" },
        name: { type: "string" },
        kind: { type: "string", enum: Gear.kinds.keys },
        retired: { type: "boolean" },
        total_distance_m: { type: "number" },
        default_sports: { type: "array", items: { type: "string", enum: Activity.sports.keys } },
        components: { type: "array", items: { type: "object", properties: component,
                                               required: component.keys.map(&:to_s), additionalProperties: false } }
      }

      output_schema(
        type: "object",
        properties: { gear: { type: "array", items: { type: "object", properties: gear, required: gear.keys.map(&:to_s),
                                                       additionalProperties: false } } },
        required: %w[gear],
        additionalProperties: false
      )

      def self.call(include_retired: false, server_context:)
        user = Current.user
        gears = user.gears.includes(:gear_defaults).order(:name)
        gears = gears.active unless include_retired
        gears = gears.sort_by { it.retired? ? 1 : 0 }
        distances = user.activities.where(gear_id: gears.map(&:id)).group(:gear_id).sum(:distance)
        components = GearComponent.active.with_distance.where(gear_id: gears.map(&:id)).order(:installed_on, :id)
                                  .group_by(&:gear_id)

        result(gear: gears.map do |gear|
          {
            id: gear.id, name: gear.name, kind: gear.kind, retired: gear.retired?,
            total_distance_m: distances.fetch(gear.id, 0).to_f,
            default_sports: gear.default_sports,
            components: components.fetch(gear.id, []).map do |part|
              { kind: part.kind, nickname: part.custom? ? part.nickname : nil, installed_on: part.installed_on.iso8601,
                distance_since_install_m: part.distance, service_interval_m: part.service_interval_km * 1_000,
                overdue: part.overdue? }
            end
          }
        end)
      end
    end
  end
end
