# Picked up automatically by the Flutter Gradle plugin for release (R8)
# builds.

# Razorpay Standard Checkout (razorpay_flutter -> com.razorpay:checkout).
# Rules from Razorpay's Android integration guide: Checkout talks to its
# WebView through @JavascriptInterface methods and reflective callbacks that
# R8 would otherwise strip or rename.
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keepattributes JavascriptInterface
-keepattributes *Annotation*
-dontwarn com.razorpay.**
-keep class com.razorpay.** { *; }
-optimizations !method/inlining/
-keepclasseswithmembers class * {
    public void onPayment*(...);
}
