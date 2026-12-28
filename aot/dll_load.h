// Maps the converted Windows DLLs at their fixed addresses without JIT.
#pragma once
int dll_load(void);            // 0 on success; prints why otherwise
void* dll_new_teb(void);       // gives the calling thread a Windows TEB
unsigned char* dll_peb(void);
int dll_start(void);          // memory calls and process heap
void dll_unknown_calls(void (*log)(const char*));
int dll_test(void (*log)(const char*));  // returns number of failed checks
