#pragma once
#include <CoreAudio/CoreAudio.h>
typedef struct PipeBuffer PipeBuffer;
PipeBuffer *pipeNew(unsigned frames, unsigned channels);
void pipeFree(PipeBuffer *);
unsigned pipeReady(PipeBuffer *);
unsigned pipeDrops(PipeBuffer *);
void pipePush(PipeBuffer *, const AudioBufferList *);
void pipePull(PipeBuffer *, AudioBufferList *, unsigned frames);
typedef struct Denoiser Denoiser;
Denoiser *noiseNew(const char *path);
void noiseFree(Denoiser *);
int noiseProcess(Denoiser *, int16_t *, unsigned samples);
