#include "AudioBridge.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

// One producer and one consumer. Neither audio callback allocates, locks or waits.
struct PipeBuffer {
    unsigned capacity, channels;
    _Atomic uint64_t head, tail;
    _Atomic unsigned drops;
    float samples[];
};
PipeBuffer *pipeNew(unsigned n, unsigned channels) {
    PipeBuffer *p = calloc(1, sizeof(*p) + n * channels * sizeof(float));
    if (p) { p->capacity = n; p->channels = channels; }
    return p;
}
void pipeFree(PipeBuffer *p) { free(p); }
unsigned pipeReady(PipeBuffer *p) {
    uint64_t t = atomic_load(&p->tail), h = atomic_load(&p->head);
    return (unsigned)(h-t);
}
unsigned pipeDrops(PipeBuffer *p) { return atomic_load(&p->drops); }
void pipePush(PipeBuffer *p, const AudioBufferList *input) {
    if (!input || !input->mNumberBuffers) return;
    const AudioBuffer *b = input->mBuffers;
    unsigned ch = b->mNumberChannels;
    if (!ch || !b->mData || (ch != 1 && ch != p->channels)) return;
    unsigned n = b->mDataByteSize / (ch * sizeof(float));
    uint64_t h = atomic_load(&p->head);
    if (h - atomic_load(&p->tail) + n > p->capacity) { atomic_fetch_add(&p->drops,n); return; }
    for (unsigned c=0; c<p->channels; c++) {
        unsigned k = ch==1 && input->mNumberBuffers>c ? c : 0;
        if (!b[k].mData || b[k].mDataByteSize < n*ch*sizeof(float)) return;
        const float *src = b[k].mData;
        for (unsigned i=0; i<n; i++) p->samples[((h+i)%p->capacity)*p->channels+c] = src[i*ch+c%ch];
    }
    atomic_store(&p->head,h+n);
}
void pipePull(PipeBuffer *p, AudioBufferList *out, unsigned frames) {
    uint64_t t = atomic_load(&p->tail);
    unsigned ready = pipeReady(p), n = ready < frames ? ready : frames;
    for (unsigned c=0; c<out->mNumberBuffers; c++) {
        AudioBuffer *b = &out->mBuffers[c];
        if (!b->mData || b->mDataByteSize < frames*sizeof(float) || b->mNumberChannels!=1) continue;
        float *dest = b->mData;
        for (unsigned i=0;i<n;i++) dest[i]=p->samples[((t+i)%p->capacity)*p->channels+c%p->channels];
        memset(dest+n,0,(frames-n)*sizeof(float));
    }
    atomic_store(&p->tail,t+n);
}
