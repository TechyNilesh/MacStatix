#ifndef MACSTATIX_SENSORS_H
#define MACSTATIX_SENSORS_H

/// Hottest CPU die temperature in degrees Celsius, or -1 when the Mac exposes none.
double ms_cpu_temperature(void);

/// The pid of the app that macOS holds responsible for `pid`, or -1.
int ms_responsible_pid(int pid);

#endif
