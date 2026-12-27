# R8 / ProGuard keep rules for IT SCANS release builds.
# Uses proguard-android-optimize.txt for full shrinking, optimization, and obfuscation.
# Avoid broad -keep rules so Play Console DEX obfuscation stays well above 25%.

# Flutter engine & plugins
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.provider.** { *; }
-keep class io.flutter.plugins.** { *; }

# flutter_pdfview JNI bindings (PdfiumCore / Shockwave)
-keep class com.shockwave.** { *; }

# ML Kit Document Scanner (play-services-mlkit-document-scanner:16.0.0 ships no consumer proguard.txt)
-keep class com.google.mlkit.vision.documentscanner.** { *; }
-keep interface com.google.mlkit.vision.documentscanner.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_document_scanner.** { *; }

# Room / WorkManager (pulled transitively by google_mobile_ads / play-services-ads).
# AGP 9 enables android.r8.strictFullModeForKeepRules by default, so Room 2.2.5's
# class-only keep rule no longer preserves the no-arg constructor called via
# reflection by androidx.startup.InitializationProvider on app launch
# (see googleads-mobile-flutter#1444, #1532).
-keepclassmembers class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { <init>(); }

# Google Play Core deferred components referenced optionally by Flutter embedding
-dontwarn com.google.android.play.core.splitcompat.**
-dontwarn com.google.android.play.core.splitinstall.**
-dontwarn com.google.android.play.core.tasks.**

# Unused ML Kit Text Recognition scripts (app only uses TextRecognitionScript.latin)
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# Keep generic signatures & annotations needed by Gson/Firestore/Google APIs reflection
-keepattributes Signature, InnerClasses, EnclosingMethod, *Annotation*
-keepattributes SourceFile, LineNumberTable
-renamesourcefileattribute SourceFile
