# frozen_string_literal: true

require "json"
require_relative "../grpc/shared"

module Weaviate
  module Collections
    module Aggregate
      # Port of weaviate.collections.grpc.aggregate._AggregateGRPC
      class AggregateGRPC < ::Weaviate::Collections::Grpc::BaseGRPC
        VECTOR_SEARCH_ARGS_MSG = "You must provide at least one of the following arguments: certainty, distance, " \
                                 "object_limit when vector searching"

        def initialize(weaviate_version:, name:, tenant:, consistency_level:, validate_arguments:)
          super(weaviate_version: weaviate_version, consistency_level: consistency_level,
                validate_arguments: validate_arguments)
          @name = name
          @tenant = tenant
        end

        def objects_count_request = create_request(objects_count: true)

        def hybrid(query:, alpha:, vector:, properties:, distance:, target_vector:, bm25_operator:, **common)
          create_request(hybrid: parse_hybrid(query, alpha, vector, properties, bm25_operator, nil, distance,
                                              target_vector), **common)
        end

        def near_media(media:, type_:, certainty:, distance:, target_vector:, **common)
          check_vector_search_args(certainty, distance, common[:object_limit])
          create_request(**parse_media(media, type_, certainty, distance, target_vector), **common)
        end

        def near_object(near_object:, certainty:, distance:, target_vector:, **common)
          check_vector_search_args(certainty, distance, common[:object_limit])
          create_request(near_object: parse_near_object(near_object, certainty, distance, target_vector), **common)
        end

        def near_text(near_text:, certainty:, distance:, move_to:, move_away:, target_vector:, **common)
          check_vector_search_args(certainty, distance, common[:object_limit])
          create_request(near_text: parse_near_text(near_text, certainty, distance, move_to, move_away, target_vector),
                         **common)
        end

        def near_vector(near_vector:, certainty:, distance:, target_vector:, **common)
          check_vector_search_args(certainty, distance, common[:object_limit])
          create_request(near_vector: parse_near_vector(near_vector, certainty, distance, target_vector), **common)
        end

        def over_all(**common)
          create_request(**common)
        end

        private

        def check_vector_search_args(certainty, distance, object_limit)
          return unless @validate_arguments && certainty.nil? && distance.nil? && object_limit.nil?

          raise ::Weaviate::Exceptions::WeaviateInvalidInputError, VECTOR_SEARCH_ARGS_MSG
        end

        def create_request(aggregations: [], filters: nil, group_by: nil, limit: nil, object_limit: nil,
                           objects_count: false, **search)
          fields = { collection: @name, aggregations: aggregations, filters: filters, group_by: group_by,
                     limit: limit, object_limit: object_limit, objects_count: objects_count, tenant: @tenant,
                     **search }
          ::Weaviate::V1::AggregateRequest.new(**fields.compact)
        end
      end

      # Port of weaviate.collections.aggregate._AggregateCollection (collection.aggregate):
      # over_all, hybrid, near_image, near_object, near_text, near_vector.
      class AggregateCollection
        Grpc = ::Weaviate::Collections::Grpc
        Out = ::Weaviate::Outputs::Aggregate
        Agg = ::Weaviate::Classes::Aggregate

        def initialize(connection:, name:, consistency_level: nil, tenant: nil, validate_arguments: true)
          @connection = connection
          @name = name
          @tenant = tenant
          @consistency_level = consistency_level
          @validate_arguments = validate_arguments
        end

        def inspect = "#<#{self.class.name} name=#{@name.inspect} tenant=#{@tenant.inspect}>"

        def over_all(filters: nil, group_by: nil, total_count: true, return_metrics: nil)
          return_metrics, group_by = normalize(return_metrics, group_by)
          request = grpc.over_all(**common_grpc(return_metrics, filters, group_by, total_count))
          to_result(!group_by.nil?, @connection.grpc_aggregate(request))
        end

        def hybrid(query, alpha: nil, vector: nil, query_properties: nil, object_limit: nil, bm25_operator: nil,
                   filters: nil, group_by: nil, target_vector: nil, max_vector_distance: nil, total_count: true,
                   return_metrics: nil)
          return_metrics, group_by = normalize(return_metrics, group_by)
          request = grpc.hybrid(query: query, alpha: alpha, vector: vector, properties: query_properties,
                                distance: max_vector_distance, target_vector: target_vector,
                                bm25_operator: bm25_operator,
                                **common_grpc(return_metrics, filters, group_by, total_count, object_limit))
          to_result(!group_by.nil?, @connection.grpc_aggregate(request))
        end

        def near_image(near_image, certainty: nil, distance: nil, object_limit: nil, filters: nil, group_by: nil,
                       target_vector: nil, total_count: true, return_metrics: nil)
          return_metrics, group_by = normalize(return_metrics, group_by)
          request = grpc.near_media(media: Util.parse_blob(near_image), type_: "image", certainty: certainty,
                                    distance: distance, target_vector: target_vector,
                                    **common_grpc(return_metrics, filters, group_by, total_count, object_limit))
          to_result(!group_by.nil?, @connection.grpc_aggregate(request))
        end

        def near_object(near_object, certainty: nil, distance: nil, object_limit: nil, filters: nil, group_by: nil,
                        target_vector: nil, total_count: true, return_metrics: nil)
          return_metrics, group_by = normalize(return_metrics, group_by)
          request = grpc.near_object(near_object: near_object, certainty: certainty, distance: distance,
                                     target_vector: target_vector,
                                     **common_grpc(return_metrics, filters, group_by, total_count, object_limit))
          to_result(!group_by.nil?, @connection.grpc_aggregate(request))
        end

        def near_text(query, certainty: nil, distance: nil, move_to: nil, move_away: nil, object_limit: nil,
                      filters: nil, group_by: nil, target_vector: nil, total_count: true, return_metrics: nil)
          return_metrics, group_by = normalize(return_metrics, group_by)
          request = grpc.near_text(near_text: query, certainty: certainty, distance: distance, move_to: move_to,
                                   move_away: move_away, target_vector: target_vector,
                                   **common_grpc(return_metrics, filters, group_by, total_count, object_limit))
          to_result(!group_by.nil?, @connection.grpc_aggregate(request))
        end

        def near_vector(near_vector, certainty: nil, distance: nil, object_limit: nil, filters: nil, group_by: nil,
                        target_vector: nil, total_count: true, return_metrics: nil)
          return_metrics, group_by = normalize(return_metrics, group_by)
          request = grpc.near_vector(near_vector: near_vector, certainty: certainty, distance: distance,
                                     target_vector: target_vector,
                                     **common_grpc(return_metrics, filters, group_by, total_count, object_limit))
          to_result(!group_by.nil?, @connection.grpc_aggregate(request))
        end

        private

        def grpc
          AggregateGRPC.new(weaviate_version: @connection.weaviate_version, name: @name, tenant: @tenant,
                            consistency_level: @consistency_level, validate_arguments: @validate_arguments)
        end

        def normalize(return_metrics, group_by)
          return_metrics = [return_metrics] unless return_metrics.nil? || return_metrics.is_a?(Array)
          group_by = Agg::GroupByAggregate.new(prop: group_by) if group_by.is_a?(String)
          [return_metrics, group_by]
        end

        def common_grpc(return_metrics, filters, group_by, total_count, object_limit = nil)
          {
            aggregations: return_metrics.nil? ? [] : return_metrics.map(&:to_grpc),
            filters: filters.nil? ? nil : Grpc::FilterToGRPC.convert(filters),
            group_by: group_by&.to_grpc,
            limit: group_by&.limit,
            objects_count: total_count,
            object_limit: object_limit
          }
        end

        # --- gRPC result parsing ---------------------------------------------

        def to_result(is_groupby, response)
          unless is_groupby
            return Out::AggregateReturn.new(
              properties: response.single_result.aggregations&.aggregations.to_a
                                  .to_h { |a| [a.property, parse_property_grpc(a)] },
              total_count: response.single_result.objects_count
            )
          end

          Out::AggregateGroupByReturn.new(
            # An unset proto message is nil in Ruby (Python returns an empty default), e.g. no groups found.
            groups: response.grouped_results&.groups.to_a.map do |group|
              Out::AggregateGroup.new(
                grouped_by: parse_grouped_by_value(group.grouped_by),
                properties: group.aggregations&.aggregations.to_a.to_h { |a| [a.property, parse_property_grpc(a)] },
                total_count: group.objects_count
              )
            end
          )
        end

        def parse_grouped_by_value(grouped_by)
          value =
            case grouped_by.value
            when :text then grouped_by.text
            when :int then grouped_by.int
            when :number then grouped_by.number
            when :boolean then grouped_by.boolean
            when :texts then grouped_by.texts.values.to_a
            when :ints then grouped_by.ints.values.to_a
            when :numbers then grouped_by.numbers.values.to_a
            when :booleans then grouped_by.booleans.values.to_a
            when :geo
              ::Weaviate::Classes::Data::GeoCoordinate.new(latitude: grouped_by.geo.latitude,
                                                           longitude: grouped_by.geo.longitude)
            else
              ::Weaviate::Warnings.unknown_type_encountered(grouped_by.value)
              nil
            end
          Out::GroupedBy.new(prop: grouped_by.path[0], value: value)
        end

        def opt(msg, field)
          msg.public_send(:"has_#{field}?") ? msg.public_send(field) : nil
        end

        def parse_property_grpc(aggregation)
          case aggregation.aggregation
          when :text
            t = aggregation.text
            Out::AggregateText.new(
              count: t.count,
              top_occurrences: t.top_occurences&.items.to_a.map { |o| Out::TopOccurrence.new(count: o.occurs, value: o.value) }
            )
          when :int
            i = aggregation.int
            Out::AggregateInteger.new(count: i.count, maximum: opt(i, :maximum), mean: opt(i, :mean),
                                      median: opt(i, :median), minimum: opt(i, :minimum), mode: opt(i, :mode),
                                      sum_: opt(i, :sum))
          when :number
            n = aggregation.number
            Out::AggregateNumber.new(count: n.count, maximum: opt(n, :maximum), mean: opt(n, :mean),
                                     median: opt(n, :median), minimum: opt(n, :minimum), mode: opt(n, :mode),
                                     sum_: opt(n, :sum))
          when :boolean
            b = aggregation.boolean
            Out::AggregateBoolean.new(count: b.count, percentage_false: opt(b, :percentage_false),
                                      percentage_true: opt(b, :percentage_true), total_false: opt(b, :total_false),
                                      total_true: opt(b, :total_true))
          when :date
            d = aggregation.date
            Out::AggregateDate.new(count: d.count, maximum: opt(d, :maximum), median: opt(d, :median),
                                   minimum: opt(d, :minimum), mode: opt(d, :mode))
          when :reference
            Out::AggregateReference.new(pointing_to: aggregation.reference.pointing_to.to_a)
          else
            raise ArgumentError, "Unknown aggregation type #{aggregation.inspect} encountered in " \
                                 "_Aggregate.__parse_property_grpc()"
          end
        end
      end
    end
  end
end
