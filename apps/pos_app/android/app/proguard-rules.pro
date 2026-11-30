# R8 already runs on every release build: Flutter's Gradle plugin turns it on (code and resources), with
# Android's own rules, Flutter's, each plugin's (the phone's WebRTC keeps org.webrtc.** itself), and this
# file, which it takes when there is one. CI looks for R8's map after the build (.github/workflows/ci.yml).
#
# The app's own Android code is three small classes that the system and Flutter reach by name (the activity,
# the service that keeps the phone line up, the channel for calls). They are kept whole: nothing to gain
# from shrinking them, and a renamed one would only show on a tablet, with the screen off, when a call comes.
-keep class org.chinasky.pos_app.** { *; }

# A crash report from a tablet names the file and the line.
-keepattributes SourceFile,LineNumberTable
