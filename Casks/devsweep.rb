cask "devsweep" do
  version "0.2.1"
  sha256 "a7bad01446b07e2069087fd95f8f2de7ed695b60721ac188f5457d478d86c60e"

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
