require_relative 'release-tag-tests'

module Spaceship
  module ConnectAPI
    class << self
      attr_accessor :token
    end

    module Platform
      IOS = 'IOS'
    end
    class Token
      def self.create(**) = :offline_token
    end

    class App
      class << self
        attr_accessor :result
        def find(*) = result
      end
    end

    class Build
      class << self
        attr_accessor :result, :query

        def all(**filters)
          self.query = filters
          result
        end
      end
    end
  end
end

class AppReviewReplacementTests < Minitest::Test
  Version = Struct.new(:id, :version_string, :app_version_state, :build)
  Submission = Struct.new(:app_store_version_for_review, :items)
  Build = Struct.new(:version, :expired)
  App = Struct.new(:id, :version, :submission) do
    def get_app_store_versions(**) = [version]
    def get_in_progress_review_submission(**) = submission
  end

  def setup
    @version = Version.new('version', '5.6.3', 'WAITING_FOR_REVIEW', Build.new('173', false))
    @app = App.new('app', @version, Submission.new(@version, [:app_version]))
    Spaceship::ConnectAPI::App.result = @app
    Spaceship::ConnectAPI::Build.result = [Build.new('174', false)]
  end

  def test_keeps_replacement_scoped_to_valid_ios_build_and_matching_submission
    assert prepare_app_review_replacement!({}, '5.6.3', '173', '174')
    query = Spaceship::ConnectAPI::Build.query
    assert_equal '174', query[:build_number]
    assert_equal '5.6.3', query[:version]
    assert_equal 'IOS', query[:platform]
    assert_equal 'VALID', query[:processing_states]
  end

  def test_wrong_build_cannot_be_withdrawn
    @version.build = Build.new('175', false)
    assert_raises(ArgumentError) { prepare_app_review_replacement!({}, '5.6.3', '173', '174') }
  end

  def test_unprocessed_build_cannot_replace
    Spaceship::ConnectAPI::Build.result = []
    assert_raises(ArgumentError) { prepare_app_review_replacement!({}, '5.6.3', '173', '174') }
  end

  def test_other_review_items_cannot_be_withdrawn
    @app.submission.items << :unrelated
    assert_raises(ArgumentError) { prepare_app_review_replacement!({}, '5.6.3', '173', '174') }
  end

  def test_published_version_cannot_be_replaced
    @version.app_version_state = 'READY_FOR_DISTRIBUTION'
    assert_raises(ArgumentError) { prepare_app_review_replacement!({}, '5.6.3', '173', '174') }
  end

  def test_retry_can_use_previously_withdrawn_version
    @version.app_version_state = 'DEVELOPER_REJECTED'
    refute prepare_app_review_replacement!({}, '5.6.3', '173', '174')
  end
end
