module boysfunc
implicit none
include "boysfunc_data1.h"

contains
    subroutine initboys()
        logical,save :: initialized = .false.
        integer :: idx, n, k
        real*8 :: x, twox, expx, denom, term, s
        if (initialized) return
        ! Compute BoysTable(1:6501, 1:27) = F_n(x) for x = 0.00, 0.01, ..., 65.00 and n = 0..26.
        ! Uses the strictly positive series for F_MaxN(x) followed by downward recurrence (zero cancellation).
        do idx = 1, 6501
            x = dble(idx - 1) * 0.01D0
            twox = 2D0 * x
            expx = exp(-x)
            denom = dble(2*MaxN + 1)
            term = 1D0 / denom
            s = term
            do k = 1, 400
                denom = denom + 2D0
                term = term * twox / denom
                s = s + term
                if (term <= 1D-16 * s) exit
            enddo
            BoysTable(idx, MaxN + 1) = expx * s
            do n = MaxN, 1, -1
                BoysTable(idx, n) = (twox * BoysTable(idx, n + 1) + expx) / dble(2*n - 1)
            enddo
        enddo
        initialized = .true.
    end subroutine

    ! Best way to calculate Boys function (double-precision table + 5-point Neville interpolation)
    function boys(x,n)
        real*8 :: boys
        real*8,intent(in) :: x
        integer,intent(in) :: n
        integer :: idx1,idx2,idx3,idx4,idx5,ipw
        real*8 :: x1,x2,x3,x4,x5,xn
        real*8 :: y1,y2,y3,y4,y5
        real*8 :: y12,y23,y34,y45
        real*8 :: y123,y234,y345
        real*8 :: y1234,y2345
        ! ================================================
        ! Accurate method.
        if (n > MaxN) then
            boys = accboys(x,n)
        else
            ! Asympotic approximation.
            if (x > BoysAsymX(n+1)) then
                xn = 1D0   !wasm port: x**(-n-0.5) = 1/(x**n*sqrt(x)) with an integer power (libm pow was 15% of the ESP time)
                do ipw = 1,n
                    xn = xn*x
                enddo
                boys = BoysAsympoticConstants(n+1)/(xn*sqrt(x))
            ! Fast method.
            else
                ! Look up.
                idx1 = int(x*100D0)+1; x1 = dble(idx1-1)*0.01D0; y1 = BoysTable(idx1,n+1)
                idx2 = idx1+1; x2 = x1+dX1; y2 = BoysTable(idx2,n+1)
                idx3 = idx1+2; x3 = x1+dX2; y3 = BoysTable(idx3,n+1)
                idx4 = idx1+3; x4 = x1+dX3; y4 = BoysTable(idx4,n+1)
                idx5 = idx1+4; x5 = x1+dX4; y5 = BoysTable(idx5,n+1)
                ! Neville interpolation.
                y12 = (x-x2)*(y1-y2)/(x1-x2)+y2
                y23 = (x-x3)*(y2-y3)/(x2-x3)+y3
                y34 = (x-x4)*(y3-y4)/(x3-x4)+y4
                y45 = (x-x5)*(y4-y5)/(x4-x5)+y5
                y123 =(x-x3)*(y12-y23)/(x1-x3)+y23
                y234 =(x-x4)*(y23-y34)/(x2-x4)+y34
                y345 =(x-x5)*(y34-y45)/(x3-x5)+y45
                y1234 = (x-x4)*(y123-y234)/(x1-x4)+y234
                y2345 = (x-x5)*(y234-y345)/(x2-x5)+y345
                boys = (x-x5)*(y1234-y2345)/(x1-x5)+y2345
            endif
        endif
    end function

    ! Accurate double-precision fallback for n > MaxN (exact positive series / asymptotic gamma).
    function accboys(x,n)
        real*8 :: accboys
        real*8,intent(in) :: x
        integer,intent(in) :: n
        integer :: k
        real*8 :: twox, denom, term, s, halfn
        ! ================================================
        if (x <= 0D0) then
            accboys = 1D0 / dble(2*n + 1)
            return
        endif
        halfn = dble(n) + 0.5D0
        if (x >= max(200D0, 2D0*dble(n) + 60D0)) then
            accboys = 0.5D0 * exp(log_gamma(halfn) - halfn*log(x))
        else
            twox = 2D0 * x
            denom = dble(2*n + 1)
            term = 1D0 / denom
            s = term
            do k = 1, 2000
                denom = denom + 2D0
                term = term * twox / denom
                s = s + term
                if (term <= 1D-16 * s) exit
            enddo
            accboys = exp(-x) * s
        endif
    end function
end module
