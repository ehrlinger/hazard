#include <string.h>
#include <math.h>
#include <float.h>

#include "common.h"
void FDHESS(double *xc,double *sx,double *H,double *stpsiz,
	    double *fneigh, double fc,
	    void (*fn)(double *,double *,int),int n)

     /***********************************************************************

    THE PURPOSE OF THIS ROUTINE IS TO CALCULATE A FINITE DIFFERENCE
    APPROXIMATION TO THE HESSIAN MATRIX OF THE OBJECTIVE FUNCTION
    BY THE FORWARD DIFFERENCE FORMULA,

    H(I,J)=(F(XC+S(I)*E(I)+S(J)*E(J))-F(XC+S(I)*E(I))-F(XC+S(J)*E(J))

               + F(XC))/(S(I)*S(J))

    WHERE E(I) IS THE I-TH UNIT COORDINATE VECTOR

           S(I)=(ETA**1/3)*MAX(ABS(XC(I)),1/SX(I))*SIGN(XC(I))

    HERE ALSO 1/SX(I) IS THE TYPICAL SIZE OF ABS(XC(I)) INPUT BY USER
    AND ETA = 10**-DIGITS, DIGITS THE NUMBER OF RELIABLE BASE 10
    DIGITS IN F(X)

    NOTE: THE ELEMENTS OF THE CALCULATED HESSIAN WILL TYPICALLY
          AGREE WITH THE TRUE VALUES IN ABOUT THE FIRST DIGITS/3
          BASE 10 DIGITS. (IN THIS SUBROUTINE, DIGITS IS ASSUMED TO BE
          ABOUT 16 AND ETA IS TAKEN TO BE 16**-13)

    THE ARGUMENTS OF THE ROUTINE HAVE THE FOLLOWING MEANINGS:

         XC()------>N-VECTOR CONTAINING THE VALUE OF X AT WHICH THE
                    HESSIAN MATRIX IS REQUIRED
         SX()------>N-VECTOR CONTAINING THE DIAGONAL ELEMENTS OF THE
                    SCALING MATRIX DX.
         H(,)<------N X N MATRIX CONTAINING THE HESSIAN ON OUTPUT.
         STPSIZ()-->N-VECTOR USED INTERNALLY FOR WORKING STORAGE
         FNEIGH()-->N-VECTOR USED INTERNALLY FOR WORKING STORAGE
         FC-------->VALUE OF THE OBJECTIVE FUNCTION AT XC().
         FN---------NAME OF EXTERNAL SUBROUTINE FOR THE CALCULATION
                    OF VALUES OF THE OBJECTIVE FUNCTION.
                           CALL FN(XC,FC,N)
         N--------->DIMENSION OF THE PROBLEM

    REF: DENNIS AND SCHNABEL, "NUMERICAL METHODS FOR UNCONSTRAINED
              OPTIMIZATION AND NONLINEAR EQUATIONS", PRENTICE-HALL,
              1983

    IMPLEMENTOR - C.R. KATHOLI

    LATEST REVISION - AUGUST 1984
                      JUN 1996 - Restored XC even if error condition

    FUNCTIONS/SUBROUTINES CALLED -

***********************************************************************/

{
  double sg,f,tempi,tempj;
  double *hii,*hij,*hji;
  int i,j,n1;

  for(i=0; i<n; i++) {
    /* CALCULATE STPSIZ(I) AND FN(XC+STPSIZ(I)*E(I)) */
    sg = ONE;
    if(xc[i]<ZERO)
      sg = -sg;
    stpsiz[i] = Params.fdheta*sg*
      ((fabs(xc[i])>(ONE/sx[i])) ? fabs(xc[i]) : ONE/sx[i]);
    tempi = xc[i];
    xc[i] += stpsiz[i];
    stpsiz[i] = xc[i]-tempi;

    /* THE LAST FEW STATEMENTS REDUCE FINITE PRECISION ERROR SLIGHTLY */
    (*fn)(xc,&f,n);
    xc[i] = tempi;
    if(Common.errorno)
      return;
    fneigh[i] = f;
  }

  /* CALCULATE ROW I OF H */
  n1 = n+1;
  for(i=0,hii=H; i<n; i++,hii+=n1) {
    tempi = xc[i];
    xc[i] += TWO*stpsiz[i];
    (*fn)(xc,&f,n);
    if(Common.errorno){
      xc[i] = tempi;
      return;
    }
    *hii = ((fc-fneigh[i])+(f-fneigh[i]))/(stpsiz[i]*stpsiz[i]);
    xc[i] = tempi+stpsiz[i];
    for(j=i+1,hij=hii+1,hji=hii+n; j<n; j++,hij++,hji+=n) {
      tempj = xc[j];
      xc[j] += stpsiz[j];
      (*fn)(xc,&f,n);
      xc[j] = tempj;
      if(Common.errorno)
	return;
      *hij = ((fc-fneigh[i])+(f-fneigh[j]))/(stpsiz[i]*stpsiz[j]);
      *hji = *hij;
    }
    xc[i] = tempi;
  }
}

/***********************************************************************

    CDHESS: CENTRAL-DIFFERENCE HESSIAN, FOR THE COVARIANCE MATRIX ONLY.

    H(I,I) = (F(XC+S(I)E(I)) - 2F(XC) + F(XC-S(I)E(I))) / S(I)**2

    H(I,J) = (F(XC+S(I)E(I)+S(J)E(J)) - F(XC+S(I)E(I)-S(J)E(J))
            - F(XC-S(I)E(I)+S(J)E(J)) + F(XC-S(I)E(I)-S(J)E(J)))
            / (4 S(I) S(J))

    The truncation error is O(S**2), against O(S) for FDHESS's forward
    differences, which made the standard errors of strongly correlated or
    near-zero parameters unreliable (#50). FDHESS is unchanged and still
    serves the optimizer; only DCOVAR calls CDHESS.

    Cost: 2N + 2N(N-1) evaluations of FN, against N + N(N+1)/2.

    XC, SX, FC, FN and N are as for FDHESS. XC is restored on return,
    including on an error return. STPSIZ() is N-vector working storage.

***********************************************************************/

/* Step for coordinate I, before it is rounded to a representable one:
   EPS**(1/4) * MAX(|X|, 1/SX). As in FDHESS, SX is 1 over the parameter's
   typical size. A relative step alone fails for a parameter near zero:
   the step is too small to survive round-off (#50). DCOVAR passes SX = 1
   for shapes and intercepts, which are on the log scale, and SX = MAX|X|
   for a covariate's coefficient, so that its floor moves the linear
   predictor by about EPS**(1/4) whatever the covariate's units. */
static double cdhess_step(double x, double sx)
{
  double typ = (sx>ZERO) ? ONE/sx : ONE;
  return pow(DBL_EPSILON,0.25)*((fabs(x)>typ) ? fabs(x) : typ);
}

void CDHESS(double *xc,double *sx,double *H,double *stpsiz,
	    double fc,void (*fn)(double *,double *,int),int n)
{
  double fpp,fpm,fmp,fmm,xi,xj;
  int i,j;

  for(i=0; i<n; i++) {
    xi = xc[i];
    xc[i] = xi+cdhess_step(xi,sx[i]);
    stpsiz[i] = xc[i]-xi;        /* a step that is exactly representable */
    xc[i] = xi;
  }

  for(i=0; i<n; i++) {
    xi = xc[i];

    /* DIAGONAL */
    xc[i] = xi+stpsiz[i];
    (*fn)(xc,&fpp,n);
    if(Common.errorno) { xc[i] = xi; return; }
    xc[i] = xi-stpsiz[i];
    (*fn)(xc,&fmm,n);
    xc[i] = xi;
    if(Common.errorno) return;
    H[i*n+i] = ((fpp-fc)+(fmm-fc))/(stpsiz[i]*stpsiz[i]);

    /* OFF-DIAGONAL, ROW I TO THE RIGHT OF THE DIAGONAL */
    for(j=i+1; j<n; j++) {
      xj = xc[j];
      xc[i] = xi+stpsiz[i]; xc[j] = xj+stpsiz[j]; (*fn)(xc,&fpp,n);
      if(Common.errorno) break;
      xc[j] = xj-stpsiz[j];                       (*fn)(xc,&fpm,n);
      if(Common.errorno) break;
      xc[i] = xi-stpsiz[i];                       (*fn)(xc,&fmm,n);
      if(Common.errorno) break;
      xc[j] = xj+stpsiz[j];                       (*fn)(xc,&fmp,n);
      if(Common.errorno) break;
      xc[i] = xi; xc[j] = xj;
      H[i*n+j] = ((fpp-fpm)-(fmp-fmm))/(4.0*stpsiz[i]*stpsiz[j]);
      H[j*n+i] = H[i*n+j];
    }
    xc[i] = xi;
    if(j<n) { xc[j] = xj; return; }   /* error inside the inner loop */
  }
}
