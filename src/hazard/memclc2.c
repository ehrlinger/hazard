#include <string.h>
#include "hazard.h"
#include "memclc2.h"

/****************************************************************/
/* MEMCLC2 called from ALOCWRK                                  */
void memclc2(int phasno,int xt1st,int *xt2nd){
  if(C->phase[phasno]==1)
    *xt2nd = xt1st+C->Nobs;
  else
    *xt2nd = xt1st+1;
}
