# For the scripts that build the Android app: finds the Android SDK and Java where a Mac usually has them.
export ANDROID_HOME=${ANDROID_HOME:-$HOME/Library/Android/sdk}
if [[ -z ${JAVA_HOME:-} && $OSTYPE == darwin* ]]; then
    found=$(/usr/libexec/java_home -v 17 2>/dev/null) && export JAVA_HOME=$found
    unset found
fi
