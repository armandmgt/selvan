require "test_helper"
require "rubocop"
require_relative "../../../lib/rubocop/cop/selvan/render_json_body"

class RenderJsonBodyTest < ActiveSupport::TestCase
  test "flags a JSON body rendered from a hash" do
    assert_equal 1, offenses("render json: { id: 1 }").size
    assert_equal 1, offenses("render(json: @activity, status: :created)").size
  end

  test "leaves views, other formats and the error helpers alone" do
    assert_empty offenses("render :edit, status: :unprocessable_content")
    assert_empty offenses("respond_to { |format| format.json }")
    assert_empty offenses("render_json_error :not_found, status: :not_found")
    assert_empty offenses("render plain: 'ok'")
  end

  private

  def offenses(source)
    processed = RuboCop::ProcessedSource.new(source, 3.4, "app/controllers/example_controller.rb")
    RuboCop::Cop::Commissioner.new([ RuboCop::Cop::Selvan::RenderJsonBody.new ]).investigate(processed).offenses
  end
end
