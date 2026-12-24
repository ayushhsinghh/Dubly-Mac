#include "AudioBridge.h"
#include <onnxruntime_c_api.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

struct Denoiser {
    const OrtApi *api;
    OrtEnv *env;
    OrtSessionOptions *opts;
    OrtSession *session;
    OrtMemoryInfo *memory;
    OrtValue *inputs[4], *outputs[4];
    float data[2][514+16896+96+1056];
    double window[512], re[512], im[512], overlap[256], previous[256], next[256];
    int16_t out[256];
    unsigned cursor;
};
void noiseFree(Denoiser *d) {
    if (!d) return;
    const OrtApi *a=d->api;
    for (int i=0;i<4;i++) {
        a->ReleaseValue(d->inputs[i]); a->ReleaseValue(d->outputs[i]);
    }
    a->ReleaseMemoryInfo(d->memory); a->ReleaseSession(d->session);
    a->ReleaseSessionOptions(d->opts); a->ReleaseEnv(d->env); free(d);
}
#define CHECK(call) do { OrtStatus *err=(call); if(err){a->ReleaseStatus(err); noiseFree(d); return NULL;} } while(0)
Denoiser *noiseNew(const char *path) {
    const OrtApi *a=OrtGetApiBase()->GetApi(ORT_API_VERSION);
    Denoiser *d=calloc(1,sizeof(*d));
    if (!d) return NULL;
    d->api=a;
    CHECK(a->CreateEnv(ORT_LOGGING_LEVEL_ERROR,"Dubly",&d->env));
    CHECK(a->CreateSessionOptions(&d->opts));
    CHECK(a->SetIntraOpNumThreads(d->opts,1));
    CHECK(a->AddSessionConfigEntry(d->opts,"session.intra_op.allow_spinning","0"));
    CHECK(a->CreateSession(d->env,path,d->opts,&d->session));
    CHECK(a->CreateCpuMemoryInfo(OrtArenaAllocator,OrtMemTypeDefault,&d->memory));
    const int64_t dims[][5]={{1,257,1,2},{2,1,16,16,33},{2,3,1,1,16},{2,1,33,16}};
    for(int i=0,offset=0;i<4;i++){
        int n=1, rank=i==1 || i==2 ? 5:4;
        for(int j=0;j<rank;j++) n*=dims[i][j];
        for(int k=0;k<2;k++) {
            CHECK(a->CreateTensorWithDataAsOrtValue(d->memory,d->data[k]+offset,n*sizeof(float),dims[i],rank,
                ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,k?&d->outputs[i]:&d->inputs[i]));
        }
        offset+=n;
    }
    for(int i=0;i<512;i++) d->window[i]=sqrt(.5-.5*cos(2*M_PI*i/512));
    return d;
}

// Same 512-sample transform and overlap-add as the Android streaming reducer.
static void fft(double *r,double *im,int sign) {
    for (int i=1,j=0;i<512;i++){
        int bit=256;
        while(j&bit){ j^=bit; bit>>=1; }
        j^=bit;
        if(i<j){
            double tmp=r[i]; r[i]=r[j]; r[j]=tmp;
            tmp=im[i]; im[i]=im[j]; im[j]=tmp;
        }
    }
    for(int width=2;width<=512;width*=2){
        for(int k=0;k<width/2;k++){
            double angle=sign*2*M_PI*k/width, c=cos(angle), s=sin(angle);
            for(int i=k;i<512;i+=width){
                int j=i+width/2;
                double x=r[j]*c-im[j]*s, y=r[j]*s+im[j]*c;
                r[j]=r[i]-x; im[j]=im[i]-y;
                r[i]+=x; im[i]+=y;
            }
        }
    }
}
static int hop(Denoiser *d){
    static const char *in[]={"mix","conv_cache","tra_cache","inter_cache"};
    static const char *out[]={"enh","conv_cache_out","tra_cache_out","inter_cache_out"};
    for(int i=0;i<256;i++){
        d->re[i]=d->previous[i]*d->window[i];
        d->re[i+256]=d->next[i]*d->window[i+256];
        d->previous[i]=d->next[i];
    }
    memset(d->im,0,sizeof(d->im));
    fft(d->re,d->im,-1);
    for(int i=0;i<=256;i++){ d->data[0][2*i]=d->re[i]; d->data[0][2*i+1]=d->im[i]; }
    OrtStatus *err=d->api->Run(d->session,NULL,in,(const OrtValue *const*)d->inputs,4,out,4,d->outputs);
    if(err){d->api->ReleaseStatus(err); return 0;}
    memcpy(d->data[0]+514,d->data[1]+514,sizeof(d->data[0])-514*sizeof(float));
    for(int i=0;i<=256;i++){
        d->re[i]=d->data[1][2*i]; d->im[i]=d->data[1][2*i+1];
        if(i && i<256){ d->re[512-i]=d->re[i]; d->im[512-i]=-d->im[i]; }
    }
    fft(d->re,d->im,1);
    for(int i=0;i<256;i++){
        double sample=(d->re[i]*d->window[i]/512+d->overlap[i])*32768;
        if(!isfinite(sample)) return 0;
        d->out[i]=lrint(fmax(-32768,fmin(32767,sample)));
        d->overlap[i]=d->re[i+256]*d->window[i+256]/512;
    }
    return 1;
}
int noiseProcess(Denoiser *d,int16_t *samples,unsigned n){
    for(unsigned i=0;i<n;i++){
        d->next[d->cursor]=samples[i]/32768.;
        samples[i]=d->out[d->cursor++];
        if(d->cursor==256){ d->cursor=0; if(!hop(d)) return 0; }
    }
    return 1;
}
