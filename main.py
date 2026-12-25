"""Root launcher for Buildozer/python-for-android packaging.

Keeps `kivy_app.*` imports identical between local Python unit tests
and the packaged Android APK.
"""

from kivy_app.main import AlIzziApp

if __name__ == "__main__":
    AlIzziApp().run()
