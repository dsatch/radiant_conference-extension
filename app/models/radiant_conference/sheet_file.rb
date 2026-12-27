require "spreadsheet"

module RadiantConference
  # Excel files: written from rows, and read back.
  module SheetFile
    module_function

    # sheets: each sheet's name and its rows. Gives the file's bytes.
    def write(sheets)
      book = ::Spreadsheet::Workbook.new
      sheets.each do |name, rows|
        sheet = book.create_worksheet(name:)
        rows.each_with_index { |row, i| sheet.row(i).replace(row) }
      end
      StringIO.new.binmode.tap { book.write(_1) }.string
    end

    def read(bytes)
      ::Spreadsheet.open(StringIO.new(bytes)).worksheets.to_h { |sheet| [sheet.name, sheet.rows.map(&:to_a)] }
    end

    # Whether the file has just these sheets and rows.
    def holds?(bytes, sheets)
      plain(read(bytes)) == plain(sheets)
    rescue StandardError
      false
    end

    # As text, without the blanks at the ends, which aren't stored.
    def plain(sheets)
      sheets.transform_values do |rows|
        trim(rows.map { |row| trim(row.map { |cell| cell.is_a?(Numeric) ? cell.to_f.to_s : cell.to_s }, "") }, [])
      end
    end

    def trim(list, blank) = list.reverse.drop_while { _1 == blank }.reverse
    private_class_method :plain, :trim
  end
end
