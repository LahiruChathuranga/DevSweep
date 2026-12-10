cask "devsweep" do
  version "0.2.3"
  sha256 "bd89ceba5b48b86cace20ef517d983ab17bb88740188983aaa36af9b18608a85"

  url "https://github.com/LahiruChathuranga/DevSweep/releases/download/v#{version}/DevSweep-#{version}.dmg"
  name "DevSweep"
  desc "Calm, native macOS disk cleaner built exclusively for developers"
  homepage "https://github.com/LahiruChathuranga/DevSweep"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "DevSweep.app"

  zap trash: [
    "~/Library/Application Support/DevSweep",
    "~/Library/Caches/com.devsweep.app",
    "~/Library/Preferences/com.devsweep.app.plist",
    "~/Library/Saved Application State/com.devsweep.app.savedState",
  ]
end
