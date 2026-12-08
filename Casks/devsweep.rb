cask "devsweep" do
  version "0.1.1"
  sha256 "00df9d58a7f767e213914ce500725e3bec1e9c2c05ff8e93831a146815fb8ff7"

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
