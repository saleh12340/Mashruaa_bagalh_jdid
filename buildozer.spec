[app]

# App identity preserved to match existing package and user SQLite database.
title = Ruboto Ruby Test
package.name = test
package.domain = com.ruboto.android11

source.dir = .
source.include_exts = py,png,ttf,db,kv
source.exclude_dirs = app,build,gradle,libs,test,public,.github,.gradle,.build-outputs,.aistudio,kivy_app/tests

version = 1.0

# Pure offline Python/Kivy/SQLite stack — zero browser engine, zero cloud.
requirements = python3,setuptools,kivy==2.3.0,sqlite3,pyjnius,arabic-reshaper,python-bidi,pillow,reportlab

icon.filename = %(source.dir)s/kivy_app/assets/icon.png
orientation = portrait
fullscreen = 0

# Android 11 (API 30) minimum target.
android.api = 33
android.minapi = 30
android.ndk = 25b
android.archs = arm64-v8a,armeabi-v7a
android.allow_backup = True
android.accept_sdk_license = True

# Least-privilege permissions: Bluetooth thermal printer only (no INTERNET, no broad storage).
android.permissions = BLUETOOTH,BLUETOOTH_ADMIN

android.logcat_filters = *:S python:D

[buildozer]
log_level = 2
warn_on_root = 1
