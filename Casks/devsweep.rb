cask "devsweep" do
  version "0.2.2"
  sha256 "b49d1535d0d3367fa7a4c81a2c3cfe453dd3e7830f7ec55381d99999c03dac5d"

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
