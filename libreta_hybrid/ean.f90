module ean
use hrr
use eanvrr
use boysfunc
implicit none 
abstract interface
    subroutine eanvrr_x_x (args, theta)
    import
        type(eanvrrargs),intent(in) :: args
        real*8,intent(out) :: theta(:)
    end subroutine
end interface
abstract interface
    subroutine hrr_x_x (AB, theta)
    import
        real*8,intent(in) :: AB(3)
        real*8,intent(inout) :: theta(:)
    end subroutine
end interface
include "ean_data1.h"
    type eanargs
        ! GTO pair quantities.
        real*8 :: p
        real*8 :: rec_p2
        real*8 :: MABdps
        real*8 :: centerP(3)
        real*8 :: PA(3)
        real*8 :: AB(3)
        ! Memory data.
        integer :: idxLAB
        integer :: idxRAB
        integer :: indices1(((MaxL+1)*(MaxL+2)/2)**2)
        integer :: indices2(((MaxL+1)*(MaxL+2)/2)**2)
        real*8 :: maxD
    endtype
    type blockargs
        ! GTO pair quantities (only screened-in pairs are stored).
        real*8,allocatable :: p(:)
        real*8,allocatable :: rec_p2(:)
        real*8,allocatable :: MABdps(:)
        real*8,allocatable :: centerP(:,:)
        real*8,allocatable :: PA(:,:)
        real*8,allocatable :: Dtilde(:,:) ! Adjoint-HRR pre-transformed density: (CTRSize, KAB)
        real*8,allocatable :: mp(:,:)     ! Exact far-field multipole coefficients (MPSize, KAB) for L<=4
        integer :: KAB
        integer :: idxLAB
    endtype    
    type vrrfunc
        procedure(eanvrr_x_x),pointer,nopass :: f
    endtype
    type hrrfunc
        procedure(hrr_x_x),pointer,nopass :: f
    endtype
    type(vrrfunc):: vrrfuncs((MaxL+1)*(MaxL+2)/2)
    type(hrrfunc):: hrrfuncs((MaxL+1)*(MaxL+2)/2)
    real*8,parameter :: PI2 = 6.28318530717958647693D0
contains
    ! Must be run once.
    subroutine initean()
    implicit none
include "ean_data2.h"
    call initboys()
    end subroutine
    ! Calculate
    !
    !  kai_mu, kai_nu: primitive GTO
    !  Int dr  kai_mu(r) (1/|r-C|) kai_nu(r) 
    !
    subroutine calcean(args, C, theta)
        type(eanargs),intent(in) :: args
        real*8,intent(in) :: C(3)
        real*8,intent(out) :: theta(:)        
        real*8 :: PC(3)
        real*8 :: pRPC2,pRPC2_2,MABpi,MexppRPC2
        type(eanvrrargs) :: vrrargs
        integer :: idxLAB
        ! ================================================
        idxLAB = args%idxLAB
        ! VRR: [0,0]^{LA+LB} -> [LA+LB,0]^{0}
        PC = args%centerP-C
        pRPC2 = args%p*dot_product(PC, PC)
        pRPC2_2 = pRPC2*2
        MABpi = args%MABdps*PI2
        MexppRPC2 = MABpi*exp(-pRPC2);
        vrrargs = eanvrrargs(pRPC2, pRPC2_2, args%rec_p2, MABpi, MexppRPC2, args%PA, PC)
        call vrrfuncs(idxLAB)%f(vrrargs, theta)
        ! Contraction: [LA+LB,0]^{0} -> (LA+LB,0)
        ! FIXME: no contraction is used now.
        theta(HRRStart(idxLAB):HRRStart(idxLAB)+CTRSize(idxLAB)-1) = &
            theta(VRRL0Start(idxLAB):VRRL0Start(idxLAB)+CTRSize(idxLAB)-1)
        ! HRR: (LA+LB,0) -> (LA,LB)
        call hrrfuncs(idxLAB)%f(args%AB, theta)
    end subroutine
    ! Pre-transform shell-pair density D(ShellPairSize) -> Dtilde(CTRSize) via exact adjoint HRR
    ! so that sum_m D(m)*(a_m|b_m) = sum_j Dtilde(j)*(a'_j|0) for every evaluation point C.
    recursive subroutine adjoint_hrr(LA, LB, AB, D, Dtilde)
        integer,intent(in) :: LA, LB
        real*8,intent(in) :: AB(3), D(:)
        real*8,intent(out) :: Dtilde(:)
        integer :: na, nb, offA, offEnd, astart, aend, lb_cur, la_cur, nb_prev
        integer :: ix, iy, iz, jx, jy, jz, ia, ib, ia_inc, ib_dec, dir, offL1
        real*8 :: val, ab_d
        real*8 :: cur(286, 21), nxt(286, 21)
        ! ================================================
        na = (LA+1)*(LA+2)/2
        nb = (LB+1)*(LB+2)/2
        if (LB == 0) then
            Dtilde(1:na) = D(1:na)
            return
        endif
        offA = LA*(LA+1)*(LA+2)/6
        do ia = 1, na
            do ib = 1, nb
                cur(offA + ia, ib) = D((ia - 1)*nb + ib)
            enddo
        enddo
        do lb_cur = LB, 1, -1
            astart = offA + 1
            aend = (LA + LB - lb_cur + 2)*(LA + LB - lb_cur + 3)*(LA + LB - lb_cur + 4)/6
            nb_prev = lb_cur*(lb_cur + 1)/2
            nxt(astart:aend, 1:nb_prev) = 0D0
            ib = 0
            do jx = lb_cur, 0, -1
                do jy = lb_cur - jx, 0, -1
                    jz = lb_cur - jx - jy
                    ib = ib + 1
                    if (jx > 0) then
                        dir = 1
                        ib_dec = ((jy + jz)*(jy + jz + 1))/2 + jz + 1
                    else if (jy > 0) then
                        dir = 2
                        ib_dec = ((jy - 1 + jz)*(jy + jz))/2 + jz + 1
                    else
                        dir = 3
                        ib_dec = ((jy + jz - 1)*(jy + jz))/2 + jz
                    endif
                    ab_d = AB(dir)
                    do la_cur = LA, LA + LB - lb_cur
                        ia = la_cur*(la_cur + 1)*(la_cur + 2)/6
                        offL1 = (la_cur + 1)*(la_cur + 2)*(la_cur + 3)/6
                        do ix = la_cur, 0, -1
                            do iy = la_cur - ix, 0, -1
                                iz = la_cur - ix - iy
                                ia = ia + 1
                                val = cur(ia, ib)
                                if (val == 0D0) cycle
                                if (dir == 1) then
                                    ia_inc = offL1 + ((iy + iz)*(iy + iz + 1))/2 + iz + 1
                                else if (dir == 2) then
                                    ia_inc = offL1 + ((iy + 1 + iz)*(iy + 2 + iz))/2 + iz + 1
                                else
                                    ia_inc = offL1 + ((iy + iz + 1)*(iy + iz + 2))/2 + iz + 2
                                endif
                                nxt(ia_inc, ib_dec) = nxt(ia_inc, ib_dec) + val
                                nxt(ia,     ib_dec) = nxt(ia,     ib_dec) + ab_d * val
                            enddo
                        enddo
                    enddo
                enddo
            enddo
            cur(astart:aend, 1:nb_prev) = nxt(astart:aend, 1:nb_prev)
        enddo
        offEnd = (LA + LB + 1)*(LA + LB + 2)*(LA + LB + 3)/6
        Dtilde(1:offEnd-offA) = cur(offA+1:offEnd, 1)
    end subroutine
    ! Build exact far-field Cartesian multipole potential coefficients mp(1:MPSize) for L = LA + LB <= 4.
    ! Exact to machine precision once p*|P - C|^2 exceeds the per-L threshold (where the Boys tail < 1e-16).
    recursive subroutine build_multipole(LA, LB, p, MABdps, PA, Dtilde, mp)
        integer,intent(in) :: LA, LB
        real*8,intent(in) :: p, MABdps, PA(3), Dtilde(:)
        real*8,intent(out) :: mp(:)
        real*8,parameter :: PI32 = 5.56832799683170784528D0 ! pi^(3/2)
        real*8 :: c(0:4,0:4,0:4), I(0:4,0:4,0:4), g(0:8)
        real*8 :: pax(0:4), pay(0:4), paz(0:4), binom(0:4,0:4)
        real*8 :: c0, inv2p, dj, cx, cy, cz, s, gx, gy, gz
        integer :: L, l_cur, j, ax, ay, az, nx, ny, nz, kx, ky, kz, r
        ! ================================================
        L = LA + LB
        c0 = MABdps * PI32 / sqrt(p)
        if (L == 0) then
            mp(1) = c0 * Dtilde(1)
            return
        endif
        ! Small binomial table for 0..4
        binom = 0D0
        do r = 0, L
            binom(r, 0) = 1D0
            binom(r, r) = 1D0
            do j = 1, r - 1
                binom(r, j) = binom(r - 1, j - 1) + binom(r - 1, j)
            enddo
        enddo
        ! Powers of PA(1:3)
        pax(0) = 1D0; pay(0) = 1D0; paz(0) = 1D0
        do r = 1, L
            pax(r) = pax(r - 1) * PA(1)
            pay(r) = pay(r - 1) * PA(2)
            paz(r) = paz(r - 1) * PA(3)
        enddo
        ! Shift sum_j Dtilde(j) * (u + PA)^a' into powers of u = r - P
        c(0:L, 0:L, 0:L) = 0D0
        j = 0
        do l_cur = LA, L
            do ax = l_cur, 0, -1
                do ay = l_cur - ax, 0, -1
                    az = l_cur - ax - ay
                    j = j + 1
                    dj = Dtilde(j)
                    if (dj == 0D0) cycle
                    do nx = 0, ax
                        cx = binom(ax, nx) * pax(ax - nx)
                        do ny = 0, ay
                            cy = binom(ay, ny) * pay(ay - ny)
                            do nz = 0, az
                                cz = binom(az, nz) * paz(az - nz)
                                c(nx, ny, nz) = c(nx, ny, nz) + dj * cx * cy * cz
                            enddo
                        enddo
                    enddo
                enddo
            enddo
        enddo
        ! 1D Gaussian moments g(2r) = (2r-1)!! / (2p)^r, g(odd) = 0
        g(0:2*L) = 0D0
        g(0) = 1D0
        inv2p = 0.5D0 / p
        do r = 1, L
            g(2*r) = g(2*r - 2) * dble(2*r - 1) * inv2p
        enddo
        ! 3D Cartesian moments I(kx, ky, kz) = int u^k Omega(P+u) du
        do kx = 0, L
            do ky = 0, L - kx
                do kz = 0, L - kx - ky
                    s = 0D0
                    do nx = 0, L
                        gx = g(kx + nx)
                        if (gx == 0D0) cycle
                        do ny = 0, L - nx
                            gy = g(ky + ny)
                            if (gy == 0D0) cycle
                            do nz = 0, L - nx - ny
                                gz = g(kz + nz)
                                if (gz == 0D0) cycle
                                s = s + c(nx, ny, nz) * gx * gy * gz
                            enddo
                        enddo
                    enddo
                    I(kx, ky, kz) = c0 * s
                enddo
            enddo
        enddo
        ! Convert Cartesian moments I -> homogeneous polynomial coefficients in R = P - C
        mp(1) = I(0,0,0)
        mp(2) = -I(1,0,0)
        mp(3) = -I(0,1,0)
        mp(4) = -I(0,0,1)
        if (L >= 2) then
            mp(5)  =  I(2,0,0) - 0.5D0*I(0,2,0) - 0.5D0*I(0,0,2)
            mp(6)  =  3D0*I(1,1,0)
            mp(7)  =  3D0*I(1,0,1)
            mp(8)  = -0.5D0*I(2,0,0) + I(0,2,0) - 0.5D0*I(0,0,2)
            mp(9)  =  3D0*I(0,1,1)
            mp(10) = -0.5D0*I(2,0,0) - 0.5D0*I(0,2,0) + I(0,0,2)
        endif
        if (L >= 3) then
            mp(11) = -I(3,0,0) + 1.5D0*I(1,2,0) + 1.5D0*I(1,0,2)
            mp(12) = -6D0*I(2,1,0) + 1.5D0*I(0,3,0) + 1.5D0*I(0,1,2)
            mp(13) = -6D0*I(2,0,1) + 1.5D0*I(0,2,1) + 1.5D0*I(0,0,3)
            mp(14) =  1.5D0*I(3,0,0) - 6D0*I(1,2,0) + 1.5D0*I(1,0,2)
            mp(15) = -15D0*I(1,1,1)
            mp(16) =  1.5D0*I(3,0,0) + 1.5D0*I(1,2,0) - 6D0*I(1,0,2)
            mp(17) =  1.5D0*I(2,1,0) - I(0,3,0) + 1.5D0*I(0,1,2)
            mp(18) =  1.5D0*I(2,0,1) - 6D0*I(0,2,1) + 1.5D0*I(0,0,3)
            mp(19) =  1.5D0*I(2,1,0) + 1.5D0*I(0,3,0) - 6D0*I(0,1,2)
            mp(20) =  1.5D0*I(2,0,1) + 1.5D0*I(0,2,1) - I(0,0,3)
        endif
        if (L >= 4) then
            mp(21) =  I(4,0,0) - 3D0*I(2,2,0) - 3D0*I(2,0,2) + 0.375D0*I(0,4,0) + 0.75D0*I(0,2,2) + 0.375D0*I(0,0,4)
            mp(22) =  10D0*I(3,1,0) - 7.5D0*I(1,3,0) - 7.5D0*I(1,1,2)
            mp(23) =  10D0*I(3,0,1) - 7.5D0*I(1,2,1) - 7.5D0*I(1,0,3)
            mp(24) = -3D0*I(4,0,0) + 20.25D0*I(2,2,0) - 2.25D0*I(2,0,2) - 3D0*I(0,4,0) - 2.25D0*I(0,2,2) + 0.75D0*I(0,0,4)
            mp(25) =  45D0*I(2,1,1) - 7.5D0*I(0,3,1) - 7.5D0*I(0,1,3)
            mp(26) = -3D0*I(4,0,0) - 2.25D0*I(2,2,0) + 20.25D0*I(2,0,2) + 0.75D0*I(0,4,0) - 2.25D0*I(0,2,2) - 3D0*I(0,0,4)
            mp(27) = -7.5D0*I(3,1,0) + 10D0*I(1,3,0) - 7.5D0*I(1,1,2)
            mp(28) = -7.5D0*I(3,0,1) + 45D0*I(1,2,1) - 7.5D0*I(1,0,3)
            mp(29) = -7.5D0*I(3,1,0) - 7.5D0*I(1,3,0) + 45D0*I(1,1,2)
            mp(30) = -7.5D0*I(3,0,1) - 7.5D0*I(1,2,1) + 10D0*I(1,0,3)
            mp(31) =  0.375D0*I(4,0,0) - 3D0*I(2,2,0) + 0.75D0*I(2,0,2) + I(0,4,0) - 3D0*I(0,2,2) + 0.375D0*I(0,0,4)
            mp(32) = -7.5D0*I(2,1,1) + 10D0*I(0,3,1) - 7.5D0*I(0,1,3)
            mp(33) =  0.75D0*I(4,0,0) - 2.25D0*I(2,2,0) - 2.25D0*I(2,0,2) - 3D0*I(0,4,0) + 20.25D0*I(0,2,2) - 3D0*I(0,0,4)
            mp(34) = -7.5D0*I(2,1,1) - 7.5D0*I(0,3,1) + 10D0*I(0,1,3)
            mp(35) =  0.375D0*I(4,0,0) + 0.75D0*I(2,2,0) - 3D0*I(2,0,2) + 0.375D0*I(0,4,0) - 3D0*I(0,2,2) + I(0,0,4)
        endif
    end subroutine
    function eanblock(args, C, theta)
        real*8 :: eanblock
        type(blockargs),intent(in) :: args
        real*8,intent(in) :: C(3)
        real*8,intent(out) :: theta(:)        
        type(eanvrrargs) :: vrrargs
        ! Per-L far-field cutoffs matching BoysAsymX where Gamma(L+1/2,T)/Gamma(L+1/2) < 1e-16
        real*8,parameter :: FarTol0 = BoysAsymX(1), FarTol1 = BoysAsymX(2), FarTol2 = BoysAsymX(3)
        real*8,parameter :: FarTol3 = BoysAsymX(4), FarTol4 = BoysAsymX(5), FarTolHi = 64D0
        integer :: KAB,idxLAB,i,j,ctrsz,vrrL0s
        real*8 :: acc, rx, ry, rz, r2, pRPC2, invr, ux, uy, uz, ux2, uy2, uz2, ux3, uy3, uz3
        ! ================================================        
        KAB = args%KAB
        idxLAB = args%idxLAB
        ctrsz = CTRSize(idxLAB)
        vrrL0s = VRRL0Start(idxLAB)
        eanblock = 0D0
        select case (idxLAB)
        case (1) ! (0,0) s-s: never needs exp(-pRPC2) or VRR call
            do i = 1,KAB
                rx = args%centerP(1,i)-C(1); ry = args%centerP(2,i)-C(2); rz = args%centerP(3,i)-C(3)
                r2 = rx*rx + ry*ry + rz*rz
                pRPC2 = args%p(i)*r2
                if (pRPC2 > FarTol0) then
                    eanblock = eanblock + args%mp(1,i)/sqrt(r2)
                else
                    eanblock = eanblock + (args%MABdps(i)*PI2*args%Dtilde(1,i))*boys(pRPC2, 0)
                endif
            enddo
        case (2) ! (1,0) p-s: exact L=1 multipole in far field
            do i = 1,KAB
                rx = args%centerP(1,i)-C(1); ry = args%centerP(2,i)-C(2); rz = args%centerP(3,i)-C(3)
                r2 = rx*rx + ry*ry + rz*rz
                pRPC2 = args%p(i)*r2
                if (pRPC2 > FarTol1) then
                    invr = 1D0/sqrt(r2)
                    ux = rx*invr; uy = ry*invr; uz = rz*invr
                    eanblock = eanblock + invr*(args%mp(1,i) + invr*( &
                        args%mp(2,i)*ux + args%mp(3,i)*uy + args%mp(4,i)*uz))
                else
                    vrrargs%PC(1) = rx; vrrargs%PC(2) = ry; vrrargs%PC(3) = rz
                    vrrargs%pRPC2 = pRPC2; vrrargs%pRPC2_2 = pRPC2*2D0
                    vrrargs%rec_p2 = args%rec_p2(i)
                    vrrargs%MABpi = args%MABdps(i)*PI2
                    vrrargs%MexppRPC2 = vrrargs%MABpi*exp(-pRPC2)
                    vrrargs%PA(1) = args%PA(1,i); vrrargs%PA(2) = args%PA(2,i); vrrargs%PA(3) = args%PA(3,i)
                    call eanvrr_1_0(vrrargs, theta)
                    eanblock = eanblock + theta(3)*args%Dtilde(1,i) + theta(4)*args%Dtilde(2,i) + theta(5)*args%Dtilde(3,i)
                endif
            enddo
        case (3, 4) ! (1,1) p-p and (2,0) d-s: exact L=2 multipole in far field
            do i = 1,KAB
                rx = args%centerP(1,i)-C(1); ry = args%centerP(2,i)-C(2); rz = args%centerP(3,i)-C(3)
                r2 = rx*rx + ry*ry + rz*rz
                pRPC2 = args%p(i)*r2
                if (pRPC2 > FarTol2) then
                    invr = 1D0/sqrt(r2)
                    ux = rx*invr; uy = ry*invr; uz = rz*invr
                    eanblock = eanblock + invr*(args%mp(1,i) + invr*( &
                        args%mp(2,i)*ux + args%mp(3,i)*uy + args%mp(4,i)*uz + invr*( &
                        args%mp(5,i)*ux*ux + args%mp(6,i)*ux*uy + args%mp(7,i)*ux*uz &
                        + args%mp(8,i)*uy*uy + args%mp(9,i)*uy*uz + args%mp(10,i)*uz*uz)))
                else
                    vrrargs%PC(1) = rx; vrrargs%PC(2) = ry; vrrargs%PC(3) = rz
                    vrrargs%pRPC2 = pRPC2; vrrargs%pRPC2_2 = pRPC2*2D0
                    vrrargs%rec_p2 = args%rec_p2(i)
                    vrrargs%MABpi = args%MABdps(i)*PI2
                    vrrargs%MexppRPC2 = vrrargs%MABpi*exp(-pRPC2)
                    vrrargs%PA(1) = args%PA(1,i); vrrargs%PA(2) = args%PA(2,i); vrrargs%PA(3) = args%PA(3,i)
                    call vrrfuncs(idxLAB)%f(vrrargs, theta)
                    acc = 0D0
                    do j = 1,ctrsz
                        acc = acc + theta(vrrL0s+j-1)*args%Dtilde(j,i)
                    enddo
                    eanblock = eanblock + acc
                endif
            enddo
        case (5, 7) ! (2,1) d-p and (3,0) f-s: exact L=3 multipole in far field
            do i = 1,KAB
                rx = args%centerP(1,i)-C(1); ry = args%centerP(2,i)-C(2); rz = args%centerP(3,i)-C(3)
                r2 = rx*rx + ry*ry + rz*rz
                pRPC2 = args%p(i)*r2
                if (pRPC2 > FarTol3) then
                    invr = 1D0/sqrt(r2)
                    ux = rx*invr; uy = ry*invr; uz = rz*invr
                    ux2 = ux*ux; uy2 = uy*uy; uz2 = uz*uz
                    eanblock = eanblock + invr*(args%mp(1,i) + invr*( &
                        args%mp(2,i)*ux + args%mp(3,i)*uy + args%mp(4,i)*uz + invr*( &
                        args%mp(5,i)*ux2 + args%mp(6,i)*ux*uy + args%mp(7,i)*ux*uz &
                        + args%mp(8,i)*uy2 + args%mp(9,i)*uy*uz + args%mp(10,i)*uz2 + invr*( &
                        args%mp(11,i)*ux2*ux + args%mp(12,i)*ux2*uy + args%mp(13,i)*ux2*uz &
                        + args%mp(14,i)*ux*uy2 + args%mp(15,i)*ux*uy*uz + args%mp(16,i)*ux*uz2 &
                        + args%mp(17,i)*uy2*uy + args%mp(18,i)*uy2*uz + args%mp(19,i)*uy*uz2 &
                        + args%mp(20,i)*uz2*uz))))
                else
                    vrrargs%PC(1) = rx; vrrargs%PC(2) = ry; vrrargs%PC(3) = rz
                    vrrargs%pRPC2 = pRPC2; vrrargs%pRPC2_2 = pRPC2*2D0
                    vrrargs%rec_p2 = args%rec_p2(i)
                    vrrargs%MABpi = args%MABdps(i)*PI2
                    vrrargs%MexppRPC2 = vrrargs%MABpi*exp(-pRPC2)
                    vrrargs%PA(1) = args%PA(1,i); vrrargs%PA(2) = args%PA(2,i); vrrargs%PA(3) = args%PA(3,i)
                    call vrrfuncs(idxLAB)%f(vrrargs, theta)
                    acc = 0D0
                    do j = 1,ctrsz
                        acc = acc + theta(vrrL0s+j-1)*args%Dtilde(j,i)
                    enddo
                    eanblock = eanblock + acc
                endif
            enddo
        case (6, 8, 11) ! (2,2) d-d, (3,1) f-p, (4,0) g-s: exact L=4 multipole in far field
            do i = 1,KAB
                rx = args%centerP(1,i)-C(1); ry = args%centerP(2,i)-C(2); rz = args%centerP(3,i)-C(3)
                r2 = rx*rx + ry*ry + rz*rz
                pRPC2 = args%p(i)*r2
                if (pRPC2 > FarTol4) then
                    invr = 1D0/sqrt(r2)
                    ux = rx*invr; uy = ry*invr; uz = rz*invr
                    ux2 = ux*ux; uy2 = uy*uy; uz2 = uz*uz
                    ux3 = ux2*ux; uy3 = uy2*uy; uz3 = uz2*uz
                    eanblock = eanblock + invr*(args%mp(1,i) + invr*( &
                        args%mp(2,i)*ux + args%mp(3,i)*uy + args%mp(4,i)*uz + invr*( &
                        args%mp(5,i)*ux2 + args%mp(6,i)*ux*uy + args%mp(7,i)*ux*uz &
                        + args%mp(8,i)*uy2 + args%mp(9,i)*uy*uz + args%mp(10,i)*uz2 + invr*( &
                        args%mp(11,i)*ux3 + args%mp(12,i)*ux2*uy + args%mp(13,i)*ux2*uz &
                        + args%mp(14,i)*ux*uy2 + args%mp(15,i)*ux*uy*uz + args%mp(16,i)*ux*uz2 &
                        + args%mp(17,i)*uy3 + args%mp(18,i)*uy2*uz + args%mp(19,i)*uy*uz2 &
                        + args%mp(20,i)*uz3 + invr*( &
                        args%mp(21,i)*ux3*ux + args%mp(22,i)*ux3*uy + args%mp(23,i)*ux3*uz &
                        + args%mp(24,i)*ux2*uy2 + args%mp(25,i)*ux2*uy*uz + args%mp(26,i)*ux2*uz2 &
                        + args%mp(27,i)*ux*uy3 + args%mp(28,i)*ux*uy2*uz + args%mp(29,i)*ux*uy*uz2 &
                        + args%mp(30,i)*ux*uz3 + args%mp(31,i)*uy3*uy + args%mp(32,i)*uy3*uz &
                        + args%mp(33,i)*uy2*uz2 + args%mp(34,i)*uy*uz3 + args%mp(35,i)*uz3*uz)))))
                else
                    vrrargs%PC(1) = rx; vrrargs%PC(2) = ry; vrrargs%PC(3) = rz
                    vrrargs%pRPC2 = pRPC2; vrrargs%pRPC2_2 = pRPC2*2D0
                    vrrargs%rec_p2 = args%rec_p2(i)
                    vrrargs%MABpi = args%MABdps(i)*PI2
                    vrrargs%MexppRPC2 = vrrargs%MABpi*exp(-pRPC2)
                    vrrargs%PA(1) = args%PA(1,i); vrrargs%PA(2) = args%PA(2,i); vrrargs%PA(3) = args%PA(3,i)
                    call vrrfuncs(idxLAB)%f(vrrargs, theta)
                    acc = 0D0
                    do j = 1,ctrsz
                        acc = acc + theta(vrrL0s+j-1)*args%Dtilde(j,i)
                    enddo
                    eanblock = eanblock + acc
                endif
            enddo
        case default ! L >= 5: skip exp(-pRPC2) when pRPC2 > FarTolHi
            do i = 1,KAB
                rx = args%centerP(1,i)-C(1); ry = args%centerP(2,i)-C(2); rz = args%centerP(3,i)-C(3)
                pRPC2 = args%p(i)*(rx*rx + ry*ry + rz*rz)
                vrrargs%PC(1) = rx; vrrargs%PC(2) = ry; vrrargs%PC(3) = rz
                vrrargs%pRPC2 = pRPC2; vrrargs%pRPC2_2 = pRPC2*2D0
                vrrargs%rec_p2 = args%rec_p2(i)
                vrrargs%MABpi = args%MABdps(i)*PI2
                if (pRPC2 > FarTolHi) then
                    vrrargs%MexppRPC2 = 0D0
                else
                    vrrargs%MexppRPC2 = vrrargs%MABpi*exp(-pRPC2)
                endif
                vrrargs%PA(1) = args%PA(1,i); vrrargs%PA(2) = args%PA(2,i); vrrargs%PA(3) = args%PA(3,i)
                call vrrfuncs(idxLAB)%f(vrrargs, theta)
                acc = 0D0
                do j = 1,ctrsz
                    acc = acc + theta(vrrL0s+j-1)*args%Dtilde(j,i)
                enddo
                eanblock = eanblock + acc
            enddo
        end select
    end function

    ! Batched x-line evaluation of eanblock at (xarr(1:nx), Cy, Cz), accumulating +V into val(1:nx).
    ! Hoists y/z coordinates, collapses 3D multipoles to 1D Horner polynomials in rx, and runs
    ! branchless SIMD loops over xarr(1:nx) whenever p*(ry^2 + rz^2) > FarTol.
    recursive subroutine eanblock_xline(args, nx, xarr, Cy, Cz, val, theta)
        type(blockargs),intent(in) :: args
        integer,intent(in) :: nx
        real*8,intent(in) :: xarr(nx), Cy, Cz
        real*8,intent(inout) :: val(nx)
        real*8,intent(out) :: theta(:)
        type(eanvrrargs) :: vrrargs
        real*8,parameter :: FarTol0 = BoysAsymX(1), FarTol1 = BoysAsymX(2), FarTol2 = BoysAsymX(3)
        real*8,parameter :: FarTol3 = BoysAsymX(4), FarTol4 = BoysAsymX(5), FarTolHi = 64D0
        integer :: KAB, idxLAB, i, ix, j, ctrsz, vrrL0s
        real*8 :: px, ry, rz, ry2, rz2, dyz2, pi_val, rx, r2, pRPC2, s2, acc
        real*8 :: m0, b0, b1, q0, q1, q2, o0, o1, o2, o3, h0, h1, h2, h3, h4
        ! ================================================
        KAB = args%KAB
        idxLAB = args%idxLAB
        ctrsz = CTRSize(idxLAB)
        vrrL0s = VRRL0Start(idxLAB)
        select case (idxLAB)
        case (1) ! (0,0) s-s
            do i = 1, KAB
                px = args%centerP(1,i)
                ry = args%centerP(2,i) - Cy
                rz = args%centerP(3,i) - Cz
                dyz2 = ry*ry + rz*rz
                pi_val = args%p(i)
                m0 = args%mp(1,i)
                if (pi_val * dyz2 > FarTol0) then
                    do ix = 1, nx
                        rx = px - xarr(ix)
                        val(ix) = val(ix) + m0 / sqrt(rx*rx + dyz2)
                    enddo
                else
                    acc = args%MABdps(i) * PI2 * args%Dtilde(1,i)
                    do ix = 1, nx
                        rx = px - xarr(ix)
                        r2 = rx*rx + dyz2
                        pRPC2 = pi_val * r2
                        if (pRPC2 > FarTol0) then
                            val(ix) = val(ix) + m0 / sqrt(r2)
                        else
                            val(ix) = val(ix) + acc * boys(pRPC2, 0)
                        endif
                    enddo
                endif
            enddo
        case (2) ! (1,0) p-s
            do i = 1, KAB
                px = args%centerP(1,i)
                ry = args%centerP(2,i) - Cy
                rz = args%centerP(3,i) - Cz
                dyz2 = ry*ry + rz*rz
                pi_val = args%p(i)
                m0 = args%mp(1,i)
                b0 = args%mp(3,i)*ry + args%mp(4,i)*rz
                b1 = args%mp(2,i)
                if (pi_val * dyz2 > FarTol1) then
                    do ix = 1, nx
                        rx = px - xarr(ix)
                        s2 = 1D0 / (rx*rx + dyz2)
                        val(ix) = val(ix) + sqrt(s2) * (m0 + s2 * (b0 + b1*rx))
                    enddo
                else
                    vrrargs%PC(2) = ry; vrrargs%PC(3) = rz
                    vrrargs%rec_p2 = args%rec_p2(i)
                    vrrargs%MABpi = args%MABdps(i) * PI2
                    vrrargs%PA(1) = args%PA(1,i); vrrargs%PA(2) = args%PA(2,i); vrrargs%PA(3) = args%PA(3,i)
                    do ix = 1, nx
                        rx = px - xarr(ix)
                        r2 = rx*rx + dyz2
                        pRPC2 = pi_val * r2
                        if (pRPC2 > FarTol1) then
                            s2 = 1D0 / r2
                            val(ix) = val(ix) + sqrt(s2) * (m0 + s2 * (b0 + b1*rx))
                        else
                            vrrargs%PC(1) = rx
                            vrrargs%pRPC2 = pRPC2; vrrargs%pRPC2_2 = pRPC2*2D0
                            vrrargs%MexppRPC2 = vrrargs%MABpi * exp(-pRPC2)
                            call eanvrr_1_0(vrrargs, theta)
                            val(ix) = val(ix) + theta(3)*args%Dtilde(1,i) + theta(4)*args%Dtilde(2,i) + theta(5)*args%Dtilde(3,i)
                        endif
                    enddo
                endif
            enddo
        case (3, 4) ! (1,1) p-p and (2,0) d-s
            do i = 1, KAB
                px = args%centerP(1,i)
                ry = args%centerP(2,i) - Cy
                rz = args%centerP(3,i) - Cz
                ry2 = ry*ry; rz2 = rz*rz; dyz2 = ry2 + rz2
                pi_val = args%p(i)
                m0 = args%mp(1,i)
                b0 = args%mp(3,i)*ry + args%mp(4,i)*rz
                b1 = args%mp(2,i)
                q0 = args%mp(8,i)*ry2 + args%mp(9,i)*ry*rz + args%mp(10,i)*rz2
                q1 = args%mp(6,i)*ry + args%mp(7,i)*rz
                q2 = args%mp(5,i)
                if (pi_val * dyz2 > FarTol2) then
                    do ix = 1, nx
                        rx = px - xarr(ix)
                        s2 = 1D0 / (rx*rx + dyz2)
                        val(ix) = val(ix) + sqrt(s2) * (m0 + s2 * (b0 + b1*rx + s2 * (q0 + rx*(q1 + rx*q2))))
                    enddo
                else
                    vrrargs%PC(2) = ry; vrrargs%PC(3) = rz
                    vrrargs%rec_p2 = args%rec_p2(i)
                    vrrargs%MABpi = args%MABdps(i) * PI2
                    vrrargs%PA(1) = args%PA(1,i); vrrargs%PA(2) = args%PA(2,i); vrrargs%PA(3) = args%PA(3,i)
                    do ix = 1, nx
                        rx = px - xarr(ix)
                        r2 = rx*rx + dyz2
                        pRPC2 = pi_val * r2
                        if (pRPC2 > FarTol2) then
                            s2 = 1D0 / r2
                            val(ix) = val(ix) + sqrt(s2) * (m0 + s2 * (b0 + b1*rx + s2 * (q0 + rx*(q1 + rx*q2))))
                        else
                            vrrargs%PC(1) = rx
                            vrrargs%pRPC2 = pRPC2; vrrargs%pRPC2_2 = pRPC2*2D0
                            vrrargs%MexppRPC2 = vrrargs%MABpi * exp(-pRPC2)
                            call vrrfuncs(idxLAB)%f(vrrargs, theta)
                            acc = 0D0
                            do j = 1, ctrsz
                                acc = acc + theta(vrrL0s+j-1)*args%Dtilde(j,i)
                            enddo
                            val(ix) = val(ix) + acc
                        endif
                    enddo
                endif
            enddo
        case (5, 7) ! (2,1) d-p and (3,0) f-s
            do i = 1, KAB
                px = args%centerP(1,i)
                ry = args%centerP(2,i) - Cy
                rz = args%centerP(3,i) - Cz
                ry2 = ry*ry; rz2 = rz*rz; dyz2 = ry2 + rz2
                pi_val = args%p(i)
                m0 = args%mp(1,i)
                b0 = args%mp(3,i)*ry + args%mp(4,i)*rz
                b1 = args%mp(2,i)
                q0 = args%mp(8,i)*ry2 + args%mp(9,i)*ry*rz + args%mp(10,i)*rz2
                q1 = args%mp(6,i)*ry + args%mp(7,i)*rz
                q2 = args%mp(5,i)
                o0 = args%mp(17,i)*ry2*ry + args%mp(18,i)*ry2*rz + args%mp(19,i)*ry*rz2 + args%mp(20,i)*rz2*rz
                o1 = args%mp(14,i)*ry2 + args%mp(15,i)*ry*rz + args%mp(16,i)*rz2
                o2 = args%mp(12,i)*ry + args%mp(13,i)*rz
                o3 = args%mp(11,i)
                if (pi_val * dyz2 > FarTol3) then
                    do ix = 1, nx
                        rx = px - xarr(ix)
                        s2 = 1D0 / (rx*rx + dyz2)
                        val(ix) = val(ix) + sqrt(s2) * (m0 + s2 * (b0 + b1*rx + s2 * ( &
                            q0 + rx*(q1 + rx*q2) + s2 * (o0 + rx*(o1 + rx*(o2 + rx*o3))))))
                    enddo
                else
                    vrrargs%PC(2) = ry; vrrargs%PC(3) = rz
                    vrrargs%rec_p2 = args%rec_p2(i)
                    vrrargs%MABpi = args%MABdps(i) * PI2
                    vrrargs%PA(1) = args%PA(1,i); vrrargs%PA(2) = args%PA(2,i); vrrargs%PA(3) = args%PA(3,i)
                    do ix = 1, nx
                        rx = px - xarr(ix)
                        r2 = rx*rx + dyz2
                        pRPC2 = pi_val * r2
                        if (pRPC2 > FarTol3) then
                            s2 = 1D0 / r2
                            val(ix) = val(ix) + sqrt(s2) * (m0 + s2 * (b0 + b1*rx + s2 * ( &
                                q0 + rx*(q1 + rx*q2) + s2 * (o0 + rx*(o1 + rx*(o2 + rx*o3))))))
                        else
                            vrrargs%PC(1) = rx
                            vrrargs%pRPC2 = pRPC2; vrrargs%pRPC2_2 = pRPC2*2D0
                            vrrargs%MexppRPC2 = vrrargs%MABpi * exp(-pRPC2)
                            call vrrfuncs(idxLAB)%f(vrrargs, theta)
                            acc = 0D0
                            do j = 1, ctrsz
                                acc = acc + theta(vrrL0s+j-1)*args%Dtilde(j,i)
                            enddo
                            val(ix) = val(ix) + acc
                        endif
                    enddo
                endif
            enddo
        case (6, 8, 11) ! (2,2) d-d, (3,1) f-p, (4,0) g-s
            do i = 1, KAB
                px = args%centerP(1,i)
                ry = args%centerP(2,i) - Cy
                rz = args%centerP(3,i) - Cz
                ry2 = ry*ry; rz2 = rz*rz; dyz2 = ry2 + rz2
                pi_val = args%p(i)
                m0 = args%mp(1,i)
                b0 = args%mp(3,i)*ry + args%mp(4,i)*rz
                b1 = args%mp(2,i)
                q0 = args%mp(8,i)*ry2 + args%mp(9,i)*ry*rz + args%mp(10,i)*rz2
                q1 = args%mp(6,i)*ry + args%mp(7,i)*rz
                q2 = args%mp(5,i)
                o0 = args%mp(17,i)*ry2*ry + args%mp(18,i)*ry2*rz + args%mp(19,i)*ry*rz2 + args%mp(20,i)*rz2*rz
                o1 = args%mp(14,i)*ry2 + args%mp(15,i)*ry*rz + args%mp(16,i)*rz2
                o2 = args%mp(12,i)*ry + args%mp(13,i)*rz
                o3 = args%mp(11,i)
                h0 = args%mp(31,i)*ry2*ry2 + args%mp(32,i)*ry2*ry*rz + args%mp(33,i)*ry2*rz2 &
                   + args%mp(34,i)*ry*rz2*rz + args%mp(35,i)*rz2*rz2
                h1 = args%mp(27,i)*ry2*ry + args%mp(28,i)*ry2*rz + args%mp(29,i)*ry*rz2 + args%mp(30,i)*rz2*rz
                h2 = args%mp(24,i)*ry2 + args%mp(25,i)*ry*rz + args%mp(26,i)*rz2
                h3 = args%mp(22,i)*ry + args%mp(23,i)*rz
                h4 = args%mp(21,i)
                if (pi_val * dyz2 > FarTol4) then
                    do ix = 1, nx
                        rx = px - xarr(ix)
                        s2 = 1D0 / (rx*rx + dyz2)
                        val(ix) = val(ix) + sqrt(s2) * (m0 + s2 * (b0 + b1*rx + s2 * ( &
                            q0 + rx*(q1 + rx*q2) + s2 * (o0 + rx*(o1 + rx*(o2 + rx*o3)) &
                            + s2 * (h0 + rx*(h1 + rx*(h2 + rx*(h3 + rx*h4))))))))
                    enddo
                else
                    vrrargs%PC(2) = ry; vrrargs%PC(3) = rz
                    vrrargs%rec_p2 = args%rec_p2(i)
                    vrrargs%MABpi = args%MABdps(i) * PI2
                    vrrargs%PA(1) = args%PA(1,i); vrrargs%PA(2) = args%PA(2,i); vrrargs%PA(3) = args%PA(3,i)
                    do ix = 1, nx
                        rx = px - xarr(ix)
                        r2 = rx*rx + dyz2
                        pRPC2 = pi_val * r2
                        if (pRPC2 > FarTol4) then
                            s2 = 1D0 / r2
                            val(ix) = val(ix) + sqrt(s2) * (m0 + s2 * (b0 + b1*rx + s2 * ( &
                                q0 + rx*(q1 + rx*q2) + s2 * (o0 + rx*(o1 + rx*(o2 + rx*o3)) &
                                + s2 * (h0 + rx*(h1 + rx*(h2 + rx*(h3 + rx*h4))))))))
                        else
                            vrrargs%PC(1) = rx
                            vrrargs%pRPC2 = pRPC2; vrrargs%pRPC2_2 = pRPC2*2D0
                            vrrargs%MexppRPC2 = vrrargs%MABpi * exp(-pRPC2)
                            call vrrfuncs(idxLAB)%f(vrrargs, theta)
                            acc = 0D0
                            do j = 1, ctrsz
                                acc = acc + theta(vrrL0s+j-1)*args%Dtilde(j,i)
                            enddo
                            val(ix) = val(ix) + acc
                        endif
                    enddo
                endif
            enddo
        case default ! L >= 5
            do i = 1, KAB
                px = args%centerP(1,i)
                ry = args%centerP(2,i) - Cy
                rz = args%centerP(3,i) - Cz
                dyz2 = ry*ry + rz*rz
                pi_val = args%p(i)
                vrrargs%PC(2) = ry; vrrargs%PC(3) = rz
                vrrargs%rec_p2 = args%rec_p2(i)
                vrrargs%MABpi = args%MABdps(i) * PI2
                vrrargs%PA(1) = args%PA(1,i); vrrargs%PA(2) = args%PA(2,i); vrrargs%PA(3) = args%PA(3,i)
                do ix = 1, nx
                    rx = px - xarr(ix)
                    pRPC2 = pi_val * (rx*rx + dyz2)
                    vrrargs%PC(1) = rx
                    vrrargs%pRPC2 = pRPC2; vrrargs%pRPC2_2 = pRPC2*2D0
                    if (pRPC2 > FarTolHi) then
                        vrrargs%MexppRPC2 = 0D0
                    else
                        vrrargs%MexppRPC2 = vrrargs%MABpi * exp(-pRPC2)
                    endif
                    call vrrfuncs(idxLAB)%f(vrrargs, theta)
                    acc = 0D0
                    do j = 1, ctrsz
                        acc = acc + theta(vrrL0s+j-1)*args%Dtilde(j,i)
                    enddo
                    val(ix) = val(ix) + acc
                enddo
            enddo
        end select
    end subroutine
end module
