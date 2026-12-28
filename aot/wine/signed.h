// Puts the signed (no-JIT) code under Windows images that Wine loads.
#pragma once
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
uint64_t signed_anon(size_t size);           // fixed address for memory a program unpacks code into, or 0
void signed_finish(void);                     // after Windows exits: trims the recording file
int signed_trim(void);                        // cut the last run's recording file to the part in use
int signed_init(void);                        // call first thing in main()
uint64_t signed_module(const uint16_t* nt_path, size_t chars);  // fixed address, or 0
void signed_apply(void* view_base);           // after Wine has mapped the image
int signed_contains(const void* p, size_t n); // does this range touch signed code?
void signed_teb_key(pthread_key_t* key);      // the thread slot the patched code reads
