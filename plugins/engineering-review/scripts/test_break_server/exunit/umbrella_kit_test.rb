require_relative "test_helper"

# The protocol kit on the ExUnit server, from the umbrella fixture's root.
class UmbrellaKitTest < Minitest::Test
  include ExunitHelper

  def fixture = UMBRELLA

  def test_the_exunit_server_passes_the_kit_on_the_umbrella
    fresh_copy do |root|
      output, status = run_script(KIT, "--root", root, "--profile", "exunit", root:)

      assert_equal ["ok cold verdicts", "ok ready once", "ok own id", "ok same verdicts, file order",
        "ok same verdicts, reverse order", "ok back to start", "ok cold change", "ok stops on EOF"], output.lines(chomp: true)
      assert_equal 0, status.exitstatus, output
      refute children_left?(root), "a process is still tracked"
    end
  end
end
