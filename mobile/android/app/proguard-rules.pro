# The Rust core is reached through JNA by name.
-keep class com.sun.jna.** { *; }
-keep class * extends com.sun.jna.** { *; }
-keep class com.pronexsteam.devilmusic.core.** { *; }
-dontwarn java.awt.**
# Called from Rust by name.
-keep class org.rustls.platformverifier.** { *; }
-keep class com.pronexsteam.devilmusic.NativeCore { *; }
