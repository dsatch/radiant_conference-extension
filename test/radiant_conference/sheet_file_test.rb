require "minitest/autorun"
require "stringio"
require "date"
require_relative "../../app/models/radiant_conference/sheet_file"

class SheetFileTest < Minitest::Test
  SheetFile = RadiantConference::SheetFile
  SHEETS = { "One" => [["Title"], ["Name", "Paid"], ["Aroha Māori", 160, nil], ["Bo\nBrown", 0]], "Two" => [["Only", nil, ""]] }.freeze

  def test_what_is_written_can_be_read_back
    bytes = SheetFile.write(SHEETS)
    assert_equal %w[One Two], SheetFile.read(bytes).keys
    assert_equal "Aroha Māori", SheetFile.read(bytes)["One"][2][0]
    assert SheetFile.holds?(bytes, SHEETS)
  end

  def test_anything_else_is_noticed
    bytes = SheetFile.write(SHEETS)
    refute SheetFile.holds?(bytes, SHEETS.merge("Two" => [["Other"]]))
    refute SheetFile.holds?(bytes, SHEETS.except("Two"))
    refute SheetFile.holds?(bytes[0, 600], SHEETS)
    refute SheetFile.holds?("", SHEETS)
  end
end
