module RadiantConference
  # Where a finished conference's spreadsheet is kept: with the site's
  # assets, for administrators and designers only. It has people's names
  # and addresses, so without the Downloads extension, which closes files,
  # it isn't put there, and whoever finishes the conference downloads it.
  module SheetStore
    module_function

    def available?
      defined?(::RadiantClipped::Asset) && defined?(::RadiantDownloads::LimitedAsset) && ::RadiantDownloads::LimitedAsset::CHOICES.include?("staff")
    end

    def find(id) = (::RadiantClipped::Asset.find_by(id:) if id && available?)

    # Saves it, and reads it back. Gives the asset, or nil if what's there
    # isn't what it should be.
    def save(sheet)
      asset = Tempfile.create(["conference", ".xls"], binmode: true) do |file|
        file.write(sheet.bytes)
        file.flush
        upload = ActionDispatch::Http::UploadedFile.new(tempfile: file, filename: sheet.filename)
        ::RadiantClipped::Asset.create!(upload:, title: sheet.title, caption: sheet.caption, access: "staff")
      end
      return asset if good?(asset, sheet)

      asset.destroy
      nil
    end

    def good?(asset, sheet)
      SheetFile.holds?(::RadiantClipped::Asset.find(asset.id).file.download, sheet.sheets)
    rescue ActiveStorage::Error
      false
    end

    # Whether the file is still there.
    def there?(asset) = !asset.nil? && asset.file.attached? && asset.file.blob.service.exist?(asset.file.blob.key)
    private_class_method :good?
  end
end
