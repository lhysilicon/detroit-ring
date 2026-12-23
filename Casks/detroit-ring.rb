cask "detroit-ring" do
  version "2.0.1"
  sha256 "c9bd1731524e441e06afbe8f354a28972365347296c5fca8f1aa8f0582332456"

  url "https://github.com/lhysilicon/detroit-ring/releases/download/v#{version}/DetroitRing.zip"
  name "Detroit Ring"
  desc "Android LED from Detroit: Become Human as status light for Claude Code sessions"
  homepage "https://github.com/lhysilicon/detroit-ring"

  depends_on macos: :ventura

  app "DetroitRing.app"
  binary "#{appdir}/DetroitRing.app/Contents/MacOS/DetroitRing", target: "detroit-ring"

  # The app is not notarized by Apple (that takes a paid account); without this, macOS refuses the first launch.
  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}/DetroitRing.app"], must_succeed: false
  end

  # Homebrew opens an app it was able to quit again after an upgrade. The signal only counts when it is uninstalled.
  uninstall quit:   "com.detroitring.app",
            signal: ["TERM", "com.detroitring.app"]

  zap trash: [
    "~/.detroit-ring",
    "~/Library/Preferences/com.detroitring.app.plist",
  ]
end
