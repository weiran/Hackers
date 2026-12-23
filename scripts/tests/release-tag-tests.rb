# Offline regression coverage; the Fastlane DSL records lanes without running them.
require 'minitest/autorun'
require 'tempfile'

module UI
  def self.user_error!(message) = raise(ArgumentError, message)
  def self.success(*) = nil
  def self.message(*) = nil
end

LANES = {}
def default_platform(*) = nil
def platform(*) = yield
def desc(*) = nil
def lane(name, &block) = LANES[name] = block
load File.expand_path('../../fastlane/Fastfile', __dir__)

class ReleaseTagTests < Minitest::Test
  TAG = 'v5.5.0+166'

  def setup
    @release_environment = %w[TESTFLIGHT_GROUPS SUBMIT_BETA_REVIEW BUILD_NUMBER CANCEL_PENDING_VERSION REPLACE_REVIEW_BUILD].to_h do |key|
      [key, ENV[key]]
    end
    ENV.delete('BUILD_NUMBER')
    ENV.delete('CANCEL_PENDING_VERSION')
    ENV.delete('REPLACE_REVIEW_BUILD')
    ENV['SUBMIT_BETA_REVIEW'] = 'true'
    # Historical releases predate the widget. Give the fixture all current targets
    # and pin their versions independently of the checkout being tested.
    @project = File.read(File.join(PROJECT, 'project.pbxproj'))
      .gsub(/MARKETING_VERSION = [^;]+;/, 'MARKETING_VERSION = 5.5.0;')
      .gsub(/CURRENT_PROJECT_VERSION = [^;]+;/, 'CURRENT_PROJECT_VERSION = 166;')
    @original_project = Object.instance_method(:release_tag_project)
    @original_latest = Object.instance_method(:latest_build_number)
    project = @project
    Object.send(:define_method, :release_tag_project) do |tag|
      UI.user_error!('Unknown tag') unless tag == ReleaseTagTests::TAG
      project
    end
    @latest = 165
    latest = -> { @latest }
    Object.send(:define_method, :latest_build_number) do |key, version|
      raise 'Wrong build lookup' unless key == :offline_key && version == '5.5.0'
      latest.call
    end
    @uploads = []
    uploads = @uploads
    Object.send(:define_method, :app_store_connect_key) { :offline_key }
    Object.send(:define_method, :release_notes) { 'Improves comment reliability.' }
    Object.send(:define_method, :log_app_store_versions) { |_| }
    Object.send(:define_method, :upload_to_testflight) { |**options| uploads << options }
    Object.send(:define_method, :upload_to_app_store) { |**options| uploads << options }
    # Simulate master having moved to the next marketing version.
    Object.send(:define_method, :marketing_version) { '9.9.9' }
    ENV['TESTFLIGHT_GROUPS'] = 'External Testers'
  end

  def teardown
    Object.send(:define_method, :release_tag_project, @original_project)
    Object.send(:define_method, :latest_build_number, @original_latest)
    @release_environment.each { |key, value| ENV[key] = value }
  end

  def test_existing_distribution_uses_tag_version
    LANES[:distribute_existing_testflight].call(release_tag: TAG)
    assert_equal '5.5.0', @uploads.fetch(0)[:app_version]
    assert_equal '166', @uploads.fetch(0)[:build_number]
  end

  def test_app_review_uses_tag_version
    LANES[:submit_app_review].call(release_tag: TAG)
    assert_equal '5.5.0', @uploads.fetch(0)[:app_version]
    assert_equal '166', @uploads.fetch(0)[:build_number]
  end

  def test_new_archive_still_requires_checkout_version
    assert_raises(ArgumentError) { validate_release_tag!(TAG) }
  end

  def test_tag_metadata_mismatch_is_rejected
    assert_raises(ArgumentError) { validate_release_tag!('v9.9.9+999999', source: :tag) }
  end

  def test_widget_metadata_must_match_the_tag
    @project.gsub!(/MARKETING_VERSION = 5\.5\.0;(?=[^}]*PRODUCT_BUNDLE_IDENTIFIER = com\.weiranzhang\.Hackers\.Widgets;)/,
                   'MARKETING_VERSION = 9.9.9;')
    error = assert_raises(ArgumentError) { validate_release_tag!(TAG, source: :tag) }
    assert_match(/HackersWidgets version/, error.message)
  end

  def test_missing_widget_is_rejected
    @project.sub!('name = HackersWidgets;', 'name = Other;')
    error = assert_raises(ArgumentError) { validate_release_tag!(TAG, source: :tag) }
    assert_match(/HackersWidgets is missing/, error.message)
  end

  def test_local_upload_checks_for_an_existing_build_before_uploading
    Tempfile.create('Hackers.ipa') do |ipa|
      [166, 167].each do |number|
        @latest = number
        assert_raises(ArgumentError) { LANES[:upload_existing_testflight].call(release_tag: TAG, ipa_path: ipa.path) }
        assert_empty @uploads
      end
    end
  end

  def test_local_upload_distributes_to_external_testers
    Tempfile.create('Hackers.ipa') do |ipa|
      LANES[:upload_existing_testflight].call(release_tag: TAG, ipa_path: ipa.path)
      upload = @uploads.fetch(0)
      assert_equal ipa.path, upload[:ipa]
      assert_equal 'Improves comment reliability.', upload[:changelog]
      assert_equal ['External Testers'], upload[:groups]
      assert upload[:distribute_external]
      assert upload[:submit_beta_review]
      refute upload[:skip_waiting_for_build_processing]
    end
  end

  def test_requested_build_cannot_override_tag
    assert_raises(ArgumentError) do
      LANES[:submit_app_review].call(release_tag: TAG, build_number: 999)
    end
    assert_empty @uploads
  end
end
