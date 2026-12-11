!===============================================================================
! Native Tier-2 Two-Electron Integral (ERI) Engine and HF Energy Module
! Pure Fortran 2008 (compatible with ifort, ifx, and gfortran; OpenMP enabled)
!
! Features:
!   - Angular momentum up to L = 5 (s, p, d, f, g, h), Cartesian and spherical
!   - Standard 1/r12 and range-separated erf(omega*r12)/r12 & erfc(omega*r12)/r12
!   - Runtime-initialized double-precision Boys function F_m(T) (m = 0..24)
!   - Analytical Rys quadrature (n = 1, 2) + runtime Chebyshev / Stieltjes +
!     Gauss-Hermite asymptotic Rys quadrature (n = 3..11)
!   - Specialized contracted HGP/OS kernels for (ss|ss)..(pp|pp) (L <= 1)
!   - General contracted Rys + outside-contraction HRR kernel for all L <= 5
!   - Shell-pair precomputation, Cauchy-Schwarz & density-weighted screening
!   - Direct OpenMP J/K builders (RHF, UHF, ROHF, general/fragment masks),
!     optional in-core 8-fold ERI builder, MO-basis (ij|kl) & J_ij/K_ij,
!     1e S/T/V_ne builder, and Hartree-Fock energy evaluator (calc_HF_energy)
!===============================================================================

module eri_mod
use, intrinsic :: iso_fortran_env, only: dp => real64, qp => real128, i8 => int64
use defvar
use util
implicit none
private

public :: dp, i8
public :: MAX_L, MAX_CART, MAX_RYS, MAX_BOYS_M
public :: RS_FULL, RS_LR, RS_SR
public :: eri_shell_t, eri_pair_t, eri_env_t, eri_work_t
public :: eri_init, eri_free, eri_work_init, eri_work_free
public :: eri_boys_eval, eri_boys_eval_rs, eri_rys_roots_weights
public :: eri_shell_quartet, eri_general_cart_L
public :: eri_build_JK, eri_build_JK_uhf, eri_build_K_batch, eri_build_incore
public :: eri_calc_mo_quartet, eri_calc_mo_JK_pairs
public :: eri_calc_1e_STV, eri_calc_HF_energy

integer, parameter :: MAX_L       = 5
integer, parameter :: MAX_CART    = 21
integer, parameter :: MAX_CART_2L = 66    ! (2*MAX_L+1)*(2*MAX_L+2)/2 for L=10
integer, parameter :: MAX_RYS     = 11    ! 2*MAX_L + 1
integer, parameter :: MAX_BOYS_M  = 24
integer, parameter :: BOYS_TAB_M  = 31
integer, parameter :: BOYS_NGRID  = 1300  ! T in [0, 65.0], step 0.05
real(dp), parameter :: BOYS_DT    = 0.05_dp
real(dp), parameter :: BOYS_INVDT = 20.0_dp
real(dp), parameter :: BOYS_TMAX  = 65.0_dp
real(dp), parameter :: PI_DP      = 3.14159265358979323846264338327950288_dp
real(dp), parameter :: SQRT_PI    = 1.77245385090551602729816748334114518_dp

integer, parameter :: RS_FULL = 0
integer, parameter :: RS_LR   = 1
integer, parameter :: RS_SR   = 2

! Rys Chebyshev interpolation table parameters for n = 3..MAX_RYS
integer, parameter :: RYS_NPAN_MAX = 20
integer, parameter :: RYS_DEG      = 17
integer, parameter :: RYS_NNODE    = RYS_DEG + 1
integer, parameter :: GL_NPAN      = 48

!-------------------------------------------------------------------------------
! Global runtime-initialized math tables (initialized once safely)
!-------------------------------------------------------------------------------
logical, save :: math_inited = .false.
logical, save :: rys_n_inited(MAX_RYS) = .false.

! Boys table
real(dp), save :: boys_tab(0:BOYS_TAB_M, 0:BOYS_NGRID)

! Canonical Cartesian ordering tables for L = 0..2*MAX_L (10)
integer, save :: ncart_of_L(0:2*MAX_L)
integer, save :: cart_lx(MAX_CART_2L, 0:2*MAX_L)
integer, save :: cart_ly(MAX_CART_2L, 0:2*MAX_L)
integer, save :: cart_lz(MAX_CART_2L, 0:2*MAX_L)
integer, save :: cart_idx_map(0:2*MAX_L, 0:2*MAX_L, 0:2*MAX_L)

! Gauss-Legendre 32-point nodes/weights on [0, 1] for Stieltjes quadrature (quad precision)
real(qp), save :: gl32_x(GL_NPAN), gl32_w(GL_NPAN)

! Gauss-Hermite positive roots/weights for asymptotic Rys (n = 1..MAX_RYS)
real(dp), save :: gh_u(MAX_RYS, MAX_RYS), gh_w(MAX_RYS, MAX_RYS)
real(dp), save :: rys_tgh(MAX_RYS)

! Piecewise Chebyshev coefficients for Rys n = 3..MAX_RYS
type :: rys_cheb_t
    integer :: npan = 0
    real(dp) :: breaks(RYS_NPAN_MAX + 1) = 0.0_dp
    real(dp), allocatable :: cu(:,:,:) ! (0:RYS_DEG, n, npan)
    real(dp), allocatable :: cw(:,:,:) ! (0:RYS_DEG, n, npan)
end type rys_cheb_t

type(rys_cheb_t), save :: rys_cheb(3:MAX_RYS)

!-------------------------------------------------------------------------------
! Basis / Shell / Pair / Environment / Workspace Types
!-------------------------------------------------------------------------------
type :: eri_shell_t
    integer :: center = 0
    integer :: L = 0
    integer :: nprim = 0
    integer :: nbas = 0          ! Actual basis count (spherical or Cartesian)
    integer :: ncar = 0          ! Cartesian count (L+1)*(L+2)/2
    integer :: bas_start = 0     ! Starting AO index in env
    integer :: bas_end = 0       ! Ending AO index in env
    logical :: is_sph = .false.
    logical :: needs_trans = .false.
    real(dp) :: coord(3) = 0.0_dp
    real(dp), allocatable :: exps(:)     ! (nprim)
    real(dp), allocatable :: coeffs(:)   ! (nprim) contraction*norm of first Cartesian comp
    real(dp), allocatable :: Tmat(:,:)   ! (ncar, nbas) canonical Cart -> AO basis
end type eri_shell_t

type :: eri_prim_pair_t
    real(dp) :: p = 0.0_dp
    real(dp) :: inv_2p = 0.0_dp
    real(dp) :: prefac = 0.0_dp  ! sqrt(2) * pi^(5/4) * ci * cj * Kab / p
    real(dp) :: Pxyz(3) = 0.0_dp
    real(dp) :: PA(3) = 0.0_dp
    real(dp) :: PB(3) = 0.0_dp
end type eri_prim_pair_t

type :: eri_pair_t
    integer :: ish = 0
    integer :: jsh = 0
    integer :: npp = 0
    real(dp) :: Q_val = 0.0_dp   ! Cauchy-Schwarz bound sqrt(max |(ij|ij)|)
    real(dp) :: AB(3) = 0.0_dp
    type(eri_prim_pair_t), allocatable :: pp(:)
end type eri_pair_t

type :: eri_env_t
    logical :: initialized = .false.
    logical :: is_prim_only = .false.
    integer :: nbasis = 0
    integer :: nshell = 0
    integer :: npair = 0
    integer :: max_L = 0
    integer :: max_nprim = 0
    integer, allocatable :: pair_idx(:,:)     ! (nshell, nshell)
    integer, allocatable :: prim_to_ebas(:)   ! (nprims) for primitive-only .wfn/.wfx
    type(eri_shell_t), allocatable :: shells(:)
    type(eri_pair_t), allocatable :: pairs(:)
    real(dp), allocatable :: Q_mat(:,:)       ! (nshell, nshell)
end type eri_env_t

type :: eri_work_t
    logical :: allocated_flag = .false.
    integer :: max_L = 0
    integer :: max_ne = 0
    integer :: max_nf = 0
    integer :: max_hrr = 0
    integer :: max_ncd = 0
    real(dp), allocatable :: Ix(:,:,:)        ! (MAX_RYS, 0:2*MAX_L, 0:2*MAX_L)
    real(dp), allocatable :: Iy(:,:,:)
    real(dp), allocatable :: Iz(:,:,:)
    real(dp), allocatable :: e0f0(:,:)        ! (max_ne, max_nf)
    real(dp), allocatable :: hrr0(:,:)        ! (max_ne_or_cd, max_hrr)
    real(dp), allocatable :: hrr1(:,:)        ! (max_ne_or_cd, max_hrr)
    real(dp), allocatable :: cd_e(:,:)        ! (max_ncd, max_ne)
    real(dp), allocatable :: cart_ab(:,:)     ! (MAX_CART**2, MAX_CART**2)
    real(dp), allocatable :: raw_q(:)         ! (MAX_CART**4)
    real(dp), allocatable :: tr_q(:)          ! (MAX_CART**4)
    real(dp), allocatable :: tmp1(:), tmp2(:), tmp3(:)
end type eri_work_t

interface
    subroutine dgemm(transa, transb, m, n, k, alpha, a, lda, b, ldb, beta, c, ldc)
        import :: dp
        character(len=1), intent(in) :: transa, transb
        integer, intent(in) :: m, n, k, lda, ldb, ldc
        real(dp), intent(in) :: alpha, beta
        real(dp), intent(in) :: a(lda, *), b(ldb, *)
        real(dp), intent(inout) :: c(ldc, *)
    end subroutine dgemm
end interface

contains

!===============================================================================
! 1. Math Initialization: Cartesian maps, Boys table, GL32, GH, Rys Chebyshev
!===============================================================================
subroutine ensure_math_init(max_L_needed)
    integer, intent(in), optional :: max_L_needed
    integer :: L_req, n_req, n

    L_req = MAX_L
    if (present(max_L_needed)) L_req = min(MAX_L, max(0, max_L_needed))
    n_req = min(MAX_RYS, 2 * L_req + 1)

    !$OMP CRITICAL (eri_math_init_lock)
    if (.not. math_inited) then
        call init_cart_tables()
        call init_boys_table()
        call init_gl32_and_gh()
        math_inited = .true.
    end if
    do n = 3, n_req
        if (.not. rys_n_inited(n)) then
            call init_rys_cheb_n(n)
            rys_n_inited(n) = .true.
        end if
    end do
    !$OMP END CRITICAL (eri_math_init_lock)
end subroutine ensure_math_init

subroutine init_cart_tables()
    integer :: L, lx, ly, lz, idx

    cart_idx_map = 0
    cart_lx = 0
    cart_ly = 0
    cart_lz = 0
    do L = 0, 2 * MAX_L
        idx = 0
        do lx = L, 0, -1
            do ly = L - lx, 0, -1
                lz = L - lx - ly
                idx = idx + 1
                cart_lx(idx, L) = lx
                cart_ly(idx, L) = ly
                cart_lz(idx, L) = lz
                cart_idx_map(lx, ly, lz) = idx
            end do
        end do
        ncart_of_L(L) = idx
    end do
end subroutine init_cart_tables

subroutine init_boys_table()
    integer :: k, m, j
    real(dp) :: T, expmT, denom, term, sumv

    do k = 0, BOYS_NGRID
        T = real(k, dp) * BOYS_DT
        if (T == 0.0_dp) then
            do m = 0, BOYS_TAB_M
                boys_tab(m, k) = 1.0_dp / real(2 * m + 1, dp)
            end do
        else
            expmT = exp(-T)
            m = BOYS_TAB_M
            denom = real(2 * m + 1, dp)
            term = 1.0_dp / denom
            sumv = term
            do j = 1, 250
                denom = denom + 2.0_dp
                term = term * (2.0_dp * T) / denom
                sumv = sumv + term
                if (term <= 1.0e-17_dp * sumv) exit
            end do
            boys_tab(m, k) = expmT * sumv
            do m = BOYS_TAB_M, 1, -1
                boys_tab(m - 1, k) = (2.0_dp * T * boys_tab(m, k) + expmT) / real(2 * m - 1, dp)
            end do
        end if
    end do
end subroutine init_boys_table

subroutine eri_boys_eval(mmax, T, F)
    integer, intent(in) :: mmax
    real(dp), intent(in) :: T
    real(dp), intent(out) :: F(0:mmax)
    integer :: m, idx
    real(dp) :: dt, val, expmT, inv2T

    if (.not. math_inited) call ensure_math_init(MAX_L)

    if (T < 1.0e-14_dp) then
        do m = 0, mmax
            F(m) = 1.0_dp / real(2 * m + 1, dp) - T / real(2 * m + 3, dp)
        end do
        return
    end if

    if (T <= BOYS_TMAX) then
        idx = nint(T * BOYS_INVDT)
        if (idx > BOYS_NGRID) idx = BOYS_NGRID
        dt = T - real(idx, dp) * BOYS_DT
        ! 7th-order Taylor expansion at mmax (remainder <= 0.025^8 / 8! < 4e-18)
        val = boys_tab(mmax + 7, idx) / 5040.0_dp
        val = boys_tab(mmax + 6, idx) / 720.0_dp  - dt * val
        val = boys_tab(mmax + 5, idx) / 120.0_dp  - dt * val
        val = boys_tab(mmax + 4, idx) / 24.0_dp   - dt * val
        val = boys_tab(mmax + 3, idx) / 6.0_dp    - dt * val
        val = boys_tab(mmax + 2, idx) * 0.5_dp    - dt * val
        val = boys_tab(mmax + 1, idx)             - dt * val
        F(mmax) = boys_tab(mmax, idx)             - dt * val

        if (mmax > 0) then
            expmT = exp(-T)
            do m = mmax, 1, -1
                F(m - 1) = (2.0_dp * T * F(m) + expmT) / real(2 * m - 1, dp)
            end do
        end if
    else
        F(0) = 0.5_dp * SQRT_PI / sqrt(T)
        if (mmax > 0) then
            inv2T = 0.5_dp / T
            if (T < 700.0_dp) then
                expmT = exp(-T)
                do m = 1, mmax
                    F(m) = (real(2 * m - 1, dp) * F(m - 1) - expmT) * inv2T
                end do
            else
                do m = 1, mmax
                    F(m) = real(2 * m - 1, dp) * F(m - 1) * inv2T
                end do
            end if
        end if
    end if
end subroutine eri_boys_eval

subroutine eri_boys_eval_rs(mmax, T, rho, omega, rs_mode, F)
    integer, intent(in) :: mmax, rs_mode
    real(dp), intent(in) :: T, rho, omega
    real(dp), intent(out) :: F(0:mmax)
    real(dp) :: theta, sqrt_theta, fac, F_lr(0:MAX_BOYS_M)
    integer :: m

    if (rs_mode == RS_FULL .or. omega <= 0.0_dp) then
        call eri_boys_eval(mmax, T, F)
        return
    end if

    theta = (omega * omega) / (omega * omega + rho)
    sqrt_theta = sqrt(theta)

    if (rs_mode == RS_LR) then
        call eri_boys_eval(mmax, theta * T, F)
        fac = sqrt_theta
        do m = 0, mmax
            F(m) = F(m) * fac
            fac = fac * theta
        end do
    else
        call eri_boys_eval(mmax, T, F)
        call eri_boys_eval(mmax, theta * T, F_lr(0:mmax))
        fac = sqrt_theta
        do m = 0, mmax
            F(m) = F(m) - F_lr(m) * fac
            fac = fac * theta
        end do
    end if
end subroutine eri_boys_eval_rs

!-------------------------------------------------------------------------------
! Implicit QL diagonalization of symmetric tridiagonal matrix (quad precision)
!-------------------------------------------------------------------------------
subroutine tridiag_ql_qp(n, d, e, z)
    integer, intent(in) :: n
    real(qp), intent(inout) :: d(n), e(n), z(n, n)
    integer :: i, l, m, iter, k
    real(qp) :: g, r, p, s, c, f, b, dd, tmp

    if (n == 1) return
    do i = 2, n
        e(i - 1) = e(i)
    end do
    e(n) = 0.0_qp

    do l = 1, n
        iter = 0
        do
            m = l
            do while (m < n)
                dd = abs(d(m)) + abs(d(m + 1))
                if (abs(e(m)) <= 1.0e-32_qp * dd) exit
                m = m + 1
            end do
            if (m == l) exit
            iter = iter + 1
            if (iter > 160) exit

            g = (d(l + 1) - d(l)) / (2.0_qp * e(l))
            r = hypot(g, 1.0_qp)
            g = d(m) - d(l) + e(l) / (g + sign(r, g))
            s = 1.0_qp
            c = 1.0_qp
            p = 0.0_qp
            do i = m - 1, l, -1
                f = s * e(i)
                b = c * e(i)
                r = hypot(f, g)
                e(i + 1) = r
                if (r == 0.0_qp) then
                    d(i + 1) = d(i + 1) - p
                    e(m) = 0.0_qp
                    exit
                end if
                s = f / r
                c = g / r
                g = d(i + 1) - p
                r = (d(i) - g) * s + 2.0_qp * c * b
                p = s * r
                d(i + 1) = g + p
                g = c * r - b
                do k = 1, n
                    f = z(k, i + 1)
                    z(k, i + 1) = s * z(k, i) + c * f
                    z(k, i) = c * z(k, i) - s * f
                end do
            end do
            if (r == 0.0_qp .and. i >= l) cycle
            d(l) = d(l) - p
            e(l) = g
            e(m) = 0.0_qp
        end do
    end do

    ! Sort eigenvalues ascending
    do i = 1, n - 1
        k = i
        p = d(i)
        do l = i + 1, n
            if (d(l) < p) then
                k = l
                p = d(l)
            end if
        end do
        if (k /= i) then
            d(k) = d(i)
            d(i) = p
            do l = 1, n
                tmp = z(l, i)
                z(l, i) = z(l, k)
                z(l, k) = tmp
            end do
        end if
    end do
end subroutine tridiag_ql_qp

subroutine init_gl32_and_gh()
    real(qp) :: d(2*MAX_RYS), e(2*MAX_RYS), z(2*MAX_RYS, 2*MAX_RYS)
    integer :: n, m, i, j, idx
    real(qp) :: x0, p1, p2, p3, pp, z1, pi_qp, sqrtpi_qp

    pi_qp = acos(-1.0_qp)
    sqrtpi_qp = sqrt(pi_qp)

    ! 32-point Gauss-Legendre on [0, 1] via Newton's method on P_32(x)
    m = GL_NPAN
    do i = 1, m / 2
        x0 = cos(pi_qp * (real(i, qp) - 0.25_qp) / (real(m, qp) + 0.5_qp))
        do j = 1, 30
            p1 = 1.0_qp
            p2 = 0.0_qp
            do n = 1, m
                p3 = p2
                p2 = p1
                p1 = ((2.0_qp * real(n, qp) - 1.0_qp) * x0 * p2 - real(n - 1, qp) * p3) / real(n, qp)
            end do
            pp = real(m, qp) * (x0 * p1 - p2) / (x0 * x0 - 1.0_qp)
            z1 = x0
            x0 = z1 - p1 / pp
            if (abs(x0 - z1) <= 1.0e-33_qp) exit
        end do
        gl32_x(i) = 0.5_qp * (1.0_qp - x0)
        gl32_x(m + 1 - i) = 0.5_qp * (1.0_qp + x0)
        gl32_w(i) = 1.0_qp / ((1.0_qp - x0 * x0) * pp * pp)
        gl32_w(m + 1 - i) = gl32_w(i)
    end do

    ! Asymptotic 2n-point Gauss-Hermite positive roots & weights for n = 1..MAX_RYS
    gh_u = 0.0_dp
    gh_w = 0.0_dp
    do n = 1, MAX_RYS
        rys_tgh(n) = 42.0_dp + 4.0_dp * real(n, dp)
        m = 2 * n
        d(1:m) = 0.0_qp
        e(1) = 0.0_qp
        do i = 2, m
            e(i) = sqrt(0.5_qp * real(i - 1, qp))
        end do
        z(1:m, 1:m) = 0.0_qp
        do i = 1, m
            z(i, i) = 1.0_qp
        end do
        call tridiag_ql_qp(m, d(1:m), e(1:m), z(1:m, 1:m))
        idx = 0
        do i = 1, m
            if (d(i) > 0.0_qp) then
                idx = idx + 1
                if (idx <= n) then
                    gh_u(idx, n) = real(d(i) * d(i), dp)
                    gh_w(idx, n) = real(sqrtpi_qp * z(1, i) * z(1, i), dp)
                end if
            end if
        end do
    end do
end subroutine init_gl32_and_gh

! Exact discretized Stieltjes solver in quad precision for n-point Rys quadrature on [0, 1]
subroutine rys_stieltjes_exact(n, T, u, w)
    integer, intent(in) :: n
    real(dp), intent(in) :: T
    real(dp), intent(out) :: u(n), w(n)
    integer, parameter :: NPTS = 2 * GL_NPAN
    real(qp) :: Tq, tmax, tsplit, tj, u_pts(NPTS), omega(NPTS)
    real(qp) :: pi_curr(NPTS), pi_prev(NPTS), pi_next(NPTS)
    real(qp) :: alpha(n), beta(n), d_diag(n), e_sub(n), z_vec(n, n)
    real(qp) :: mu0, s_norm, s_num, val
    integer :: j, k

    if (n == 1) then
        block
            real(dp) :: F01(0:1)
            call eri_boys_eval(1, T, F01)
            w(1) = F01(0)
            u(1) = F01(1) / F01(0)
        end block
        return
    end if

    Tq = real(T, qp)
    tmax = 1.0_qp
    if (Tq > 90.0_qp) tmax = min(1.0_qp, sqrt(90.0_qp / Tq))
    tsplit = min(0.25_qp * tmax, 1.5_qp / sqrt(max(Tq, 1.0_qp)))
    if (tsplit <= 0.0_qp .or. tsplit >= tmax) tsplit = 0.5_qp * tmax

    do j = 1, GL_NPAN
        tj = tsplit * gl32_x(j)
        u_pts(j) = tj * tj
        omega(j) = tsplit * gl32_w(j) * exp(-Tq * u_pts(j))

        tj = tsplit + (tmax - tsplit) * gl32_x(j)
        u_pts(GL_NPAN + j) = tj * tj
        omega(GL_NPAN + j) = (tmax - tsplit) * gl32_w(j) * exp(-Tq * u_pts(GL_NPAN + j))
    end do

    mu0 = sum(omega)
    pi_prev = 0.0_qp
    pi_curr = 1.0_qp
    s_norm = mu0
    s_num = dot_product(omega, u_pts)
    alpha(1) = s_num / s_norm
    beta(1) = 0.0_qp

    do k = 2, n
        do j = 1, NPTS
            pi_next(j) = (u_pts(j) - alpha(k - 1)) * pi_curr(j) - beta(k - 1) * pi_prev(j)
        end do
        val = 0.0_qp
        s_num = 0.0_qp
        do j = 1, NPTS
            tj = omega(j) * pi_next(j) * pi_next(j)
            val = val + tj
            s_num = s_num + tj * u_pts(j)
        end do
        beta(k) = val / s_norm
        alpha(k) = s_num / val
        s_norm = val
        pi_prev = pi_curr
        pi_curr = pi_next
    end do

    d_diag = alpha
    e_sub(1) = 0.0_qp
    do k = 2, n
        e_sub(k) = sqrt(max(beta(k), 0.0_qp))
    end do
    z_vec = 0.0_qp
    do k = 1, n
        z_vec(k, k) = 1.0_qp
    end do
    call tridiag_ql_qp(n, d_diag, e_sub, z_vec)

    do k = 1, n
        u(k) = real(min(max(d_diag(k), 0.0_qp), 1.0_qp), dp)
        w(k) = real(mu0 * z_vec(1, k) * z_vec(1, k), dp)
    end do
end subroutine rys_stieltjes_exact

subroutine init_rys_cheb_n(n)
    integer, intent(in) :: n
    real(dp), parameter :: base_breaks(20) = [ &
        0.0_dp, 0.25_dp, 0.75_dp, 1.5_dp, 2.5_dp, 4.0_dp, 6.0_dp, 8.5_dp, &
        11.5_dp, 15.0_dp, 19.0_dp, 24.0_dp, 30.0_dp, 37.0_dp, 45.0_dp, &
        54.0_dp, 64.0_dp, 75.0_dp, 86.0_dp, 98.0_dp ]
    integer :: ip, j, k, r, npan
    real(dp) :: t_max, a, b, theta, Tval, scale_c
    real(dp) :: u_nodes(n, RYS_NNODE), w_nodes(n, RYS_NNODE), u_tmp(n), w_tmp(n)
    real(dp) :: sum_u, sum_w

    t_max = rys_tgh(n)
    npan = 0
    rys_cheb(n)%breaks(1) = 0.0_dp
    do ip = 2, size(base_breaks)
        if (base_breaks(ip) < t_max - 1.0e-9_dp) then
            npan = npan + 1
            rys_cheb(n)%breaks(npan + 1) = base_breaks(ip)
        else
            npan = npan + 1
            rys_cheb(n)%breaks(npan + 1) = t_max
            exit
        end if
    end do
    if (rys_cheb(n)%breaks(npan + 1) < t_max) then
        npan = npan + 1
        rys_cheb(n)%breaks(npan + 1) = t_max
    end if
    rys_cheb(n)%npan = npan

    allocate(rys_cheb(n)%cu(0:RYS_DEG, n, npan))
    allocate(rys_cheb(n)%cw(0:RYS_DEG, n, npan))

    scale_c = 2.0_dp / real(RYS_NNODE, dp)
    do ip = 1, npan
        a = rys_cheb(n)%breaks(ip)
        b = rys_cheb(n)%breaks(ip + 1)
        do j = 1, RYS_NNODE
            theta = PI_DP * (real(j, dp) - 0.5_dp) / real(RYS_NNODE, dp)
            Tval = 0.5_dp * (a + b) + 0.5_dp * (b - a) * cos(theta)
            call rys_stieltjes_exact(n, Tval, u_tmp, w_tmp)
            u_nodes(:, j) = u_tmp
            w_nodes(:, j) = w_tmp
        end do
        do r = 1, n
            do k = 0, RYS_DEG
                sum_u = 0.0_dp
                sum_w = 0.0_dp
                do j = 1, RYS_NNODE
                    theta = cos(real(k, dp) * PI_DP * (real(j, dp) - 0.5_dp) / real(RYS_NNODE, dp))
                    sum_u = sum_u + u_nodes(r, j) * theta
                    sum_w = sum_w + w_nodes(r, j) * theta
                end do
                rys_cheb(n)%cu(k, r, ip) = scale_c * sum_u
                rys_cheb(n)%cw(k, r, ip) = scale_c * sum_w
            end do
        end do
    end do
end subroutine init_rys_cheb_n

subroutine eri_rys_roots_weights(n, T, u, w)
    integer, intent(in) :: n
    real(dp), intent(in) :: T
    real(dp), intent(out) :: u(n), w(n)
    real(dp) :: F03(0:3), invT, invSqrtT, m0, m1, m2, m3, a0, a1, b1, disc, sqd
    real(dp) :: a, b, x, x2, d1, d2, dn, c0
    integer :: ip, lo, hi, mid, r, k

    if (.not. math_inited) then
        call ensure_math_init(MAX_L)
    else if (n >= 3 .and. .not. rys_n_inited(n)) then
        call ensure_math_init(MAX_L)
    end if

    if (n == 1) then
        call eri_boys_eval(1, T, F03(0:1))
        w(1) = F03(0)
        u(1) = F03(1) / F03(0)
        return
    end if

    if (n == 2) then
        if (T > 50.0_dp) then
            invT = 1.0_dp / T
            invSqrtT = sqrt(invT)
            u(1) = gh_u(1, 2) * invT
            u(2) = gh_u(2, 2) * invT
            w(1) = gh_w(1, 2) * invSqrtT
            w(2) = gh_w(2, 2) * invSqrtT
            return
        end if
        call eri_boys_eval(3, T, F03)
        m0 = F03(0); m1 = F03(1); m2 = F03(2); m3 = F03(3)
        a0 = m1 / m0
        b1 = m2 / m0 - a0 * a0
        if (b1 <= 1.0e-30_dp) then
            u(1) = a0; u(2) = a0
            w(1) = 0.5_dp * m0; w(2) = 0.5_dp * m0
            return
        end if
        a1 = (m3 - 2.0_dp * a0 * m2 + a0 * a0 * m1) / (m0 * b1)
        disc = (a0 - a1) * (a0 - a1) + 4.0_dp * b1
        sqd = sqrt(max(disc, 0.0_dp))
        u(1) = 0.5_dp * (a0 + a1 - sqd)
        u(2) = 0.5_dp * (a0 + a1 + sqd)
        w(1) = (m0 * u(2) - m1) / (u(2) - u(1))
        w(2) = m0 - w(1)
        return
    end if

    if (T >= rys_tgh(n)) then
        invT = 1.0_dp / T
        invSqrtT = sqrt(invT)
        do r = 1, n
            u(r) = gh_u(r, n) * invT
            w(r) = gh_w(r, n) * invSqrtT
        end do
        return
    end if

    ! Binary search panel in [0, rys_tgh(n)]
    lo = 1
    hi = rys_cheb(n)%npan
    do while (lo < hi)
        mid = (lo + hi) / 2
        if (T <= rys_cheb(n)%breaks(mid + 1)) then
            hi = mid
        else
            lo = mid + 1
        end if
    end do
    ip = lo
    a = rys_cheb(n)%breaks(ip)
    b = rys_cheb(n)%breaks(ip + 1)
    x = (2.0_dp * T - (a + b)) / (b - a)
    x2 = 2.0_dp * x

    ! Clenshaw evaluation for u(r) and w(r)
    do r = 1, n
        d1 = 0.0_dp; d2 = 0.0_dp
        do k = RYS_DEG, 1, -1
            dn = x2 * d1 - d2 + rys_cheb(n)%cu(k, r, ip)
            d2 = d1
            d1 = dn
        end do
        c0 = 0.5_dp * rys_cheb(n)%cu(0, r, ip)
        u(r) = x * d1 - d2 + c0

        d1 = 0.0_dp; d2 = 0.0_dp
        do k = RYS_DEG, 1, -1
            dn = x2 * d1 - d2 + rys_cheb(n)%cw(k, r, ip)
            d2 = d1
            d1 = dn
        end do
        c0 = 0.5_dp * rys_cheb(n)%cw(0, r, ip)
        w(r) = x * d1 - d2 + c0
    end do
end subroutine eri_rys_roots_weights

!===============================================================================
! 2. Multiwfn Spherical-to-Cartesian Tables (matching sub.f90 gensphcartab)
!===============================================================================
subroutine eri_gensphcartab(iprog, matd, matf, matg, math)
    integer, intent(in) :: iprog
    real(dp), intent(out) :: matd(6, 5), matf(10, 7), matg(15, 9), math(21, 11)

    matd = 0.0_dp
    matf = 0.0_dp
    matg = 0.0_dp
    math = 0.0_dp

    ! 5D -> 6D (XX,YY,ZZ,XY,XZ,YZ)
    matd(1:3, 1) = [ -0.5_dp, -0.5_dp, 1.0_dp ]
    matd(5, 2) = 1.0_dp
    matd(6, 3) = 1.0_dp
    matd(1:2, 4) = [ sqrt(3.0_dp) / 2.0_dp, -sqrt(3.0_dp) / 2.0_dp ]
    matd(4, 5) = 1.0_dp

    ! 7F -> 10F (XXX,YYY,ZZZ,XYY,XXY,XXZ,XZZ,YZZ,YYZ,XYZ)
    matf(3, 1)  = 1.0_dp
    matf(6, 1)  = -1.5_dp / sqrt(5.0_dp)
    matf(9, 1)  = -1.5_dp / sqrt(5.0_dp)
    matf(1, 2)  = -sqrt(3.0_dp / 8.0_dp)
    matf(4, 2)  = -sqrt(3.0_dp / 40.0_dp)
    matf(7, 2)  = sqrt(6.0_dp / 5.0_dp)
    matf(2, 3)  = -sqrt(3.0_dp / 8.0_dp)
    matf(5, 3)  = -sqrt(3.0_dp / 40.0_dp)
    matf(8, 3)  = sqrt(6.0_dp / 5.0_dp)
    matf(6, 4)  = sqrt(3.0_dp) / 2.0_dp
    matf(9, 4)  = -sqrt(3.0_dp) / 2.0_dp
    matf(10, 5) = 1.0_dp
    matf(1, 6)  = sqrt(5.0_dp / 8.0_dp)
    matf(4, 6)  = -3.0_dp / sqrt(8.0_dp)
    matf(2, 7)  = -sqrt(5.0_dp / 8.0_dp)
    matf(5, 7)  = 3.0_dp / sqrt(8.0_dp)

    if (iprog == 1) then
        ! .fch / .mwfn 15G
        matg(1, 1)  = 1.0_dp
        matg(3, 1)  = -3.0_dp * sqrt(3.0_dp / 35.0_dp)
        matg(5, 1)  = 3.0_dp / 8.0_dp
        matg(10, 1) = -3.0_dp * sqrt(3.0_dp / 35.0_dp)
        matg(12, 1) = 3.0_dp / 4.0_dp * sqrt(3.0_dp / 35.0_dp)
        matg(15, 1) = 3.0_dp / 8.0_dp

        matg(6, 2)  = 2.0_dp * sqrt(5.0_dp / 14.0_dp)
        matg(8, 2)  = -1.5_dp / sqrt(14.0_dp)
        matg(13, 2) = -1.5_dp * sqrt(5.0_dp / 14.0_dp)

        matg(2, 3)  = 2.0_dp * sqrt(5.0_dp / 14.0_dp)
        matg(4, 3)  = -1.5_dp * sqrt(5.0_dp / 14.0_dp)
        matg(11, 3) = -1.5_dp / sqrt(14.0_dp)

        matg(3, 4)  = -3.0_dp * sqrt(3.0_dp / 28.0_dp)
        matg(5, 4)  = sqrt(5.0_dp) / 4.0_dp
        matg(10, 4) = 3.0_dp * sqrt(3.0_dp / 28.0_dp)
        matg(15, 4) = -sqrt(5.0_dp) / 4.0_dp

        matg(7, 5)  = 3.0_dp / sqrt(7.0_dp)
        matg(9, 5)  = -sqrt(5.0_dp / 28.0_dp)
        matg(14, 5) = -sqrt(5.0_dp / 28.0_dp)

        matg(8, 6)  = -3.0_dp / sqrt(8.0_dp)
        matg(13, 6) = sqrt(5.0_dp / 8.0_dp)

        matg(4, 7)  = -sqrt(5.0_dp / 8.0_dp)
        matg(11, 7) = 3.0_dp / sqrt(8.0_dp)

        matg(5, 8)  = sqrt(35.0_dp) / 8.0_dp
        matg(12, 8) = -0.75_dp * sqrt(3.0_dp)
        matg(15, 8) = sqrt(35.0_dp) / 8.0_dp

        matg(9, 9)  = -sqrt(5.0_dp) / 2.0_dp
        matg(14, 9) = sqrt(5.0_dp) / 2.0_dp
    else
        ! .molden 15G
        matg(3, 1)  = 1.0_dp
        matg(1, 1)  = 3.0_dp / 8.0_dp
        matg(2, 1)  = 3.0_dp / 8.0_dp
        matg(11, 1) = -3.0_dp * sqrt(3.0_dp / 35.0_dp)
        matg(12, 1) = -3.0_dp * sqrt(3.0_dp / 35.0_dp)
        matg(10, 1) = 3.0_dp / 4.0_dp * sqrt(3.0_dp / 35.0_dp)

        matg(8, 2)  = 2.0_dp * sqrt(5.0_dp / 14.0_dp)
        matg(5, 2)  = -1.5_dp * sqrt(5.0_dp / 14.0_dp)
        matg(14, 2) = -1.5_dp / sqrt(14.0_dp)

        matg(9, 3)  = 2.0_dp * sqrt(5.0_dp / 14.0_dp)
        matg(7, 3)  = -1.5_dp * sqrt(5.0_dp / 14.0_dp)
        matg(13, 3) = -1.5_dp / sqrt(14.0_dp)

        matg(11, 4) = 3.0_dp * sqrt(3.0_dp / 28.0_dp)
        matg(12, 4) = -3.0_dp * sqrt(3.0_dp / 28.0_dp)
        matg(1, 4)  = -sqrt(5.0_dp) / 4.0_dp
        matg(2, 4)  = sqrt(5.0_dp) / 4.0_dp

        matg(15, 5) = 3.0_dp / sqrt(7.0_dp)
        matg(4, 5)  = -sqrt(5.0_dp / 28.0_dp)
        matg(6, 5)  = -sqrt(5.0_dp / 28.0_dp)

        matg(5, 6)  = sqrt(5.0_dp / 8.0_dp)
        matg(14, 6) = -3.0_dp / sqrt(8.0_dp)

        matg(7, 7)  = -sqrt(5.0_dp / 8.0_dp)
        matg(13, 7) = 3.0_dp / sqrt(8.0_dp)

        matg(1, 8)  = sqrt(35.0_dp) / 8.0_dp
        matg(2, 8)  = sqrt(35.0_dp) / 8.0_dp
        matg(10, 8) = -0.75_dp * sqrt(3.0_dp)

        matg(4, 9)  = sqrt(5.0_dp) / 2.0_dp
        matg(6, 9)  = -sqrt(5.0_dp) / 2.0_dp
    end if

    ! 11H -> 21H
    math(1, 1)  = 1.0_dp
    math(12, 1) = -5.0_dp / sqrt(21.0_dp)
    math(3, 1)  = -5.0_dp / sqrt(21.0_dp)
    math(19, 1) = 5.0_dp / 8.0_dp
    math(5, 1)  = 5.0_dp / 8.0_dp
    math(14, 1) = sqrt(15.0_dp / 7.0_dp) / 4.0_dp

    math(7, 2)  = sqrt(5.0_dp / 3.0_dp)
    math(16, 2) = -3.0_dp * sqrt(5.0_dp / 28.0_dp)
    math(9, 2)  = -3.0_dp / sqrt(28.0_dp)
    math(21, 2) = sqrt(15.0_dp) / 8.0_dp
    math(11, 2) = sqrt(5.0_dp / 3.0_dp) / 8.0_dp
    math(18, 2) = sqrt(5.0_dp / 7.0_dp) / 4.0_dp

    math(2, 3)  = sqrt(5.0_dp / 3.0_dp)
    math(4, 3)  = -3.0_dp * sqrt(5.0_dp / 28.0_dp)
    math(13, 3) = -3.0_dp / sqrt(28.0_dp)
    math(6, 3)  = sqrt(15.0_dp) / 8.0_dp
    math(20, 3) = sqrt(5.0_dp / 3.0_dp) / 8.0_dp
    math(15, 3) = sqrt(5.0_dp / 7.0_dp) / 4.0_dp

    math(12, 4) = sqrt(5.0_dp) / 2.0_dp
    math(3, 4)  = -sqrt(5.0_dp) / 2.0_dp
    math(19, 4) = -sqrt(35.0_dp / 3.0_dp) / 4.0_dp
    math(5, 4)  = sqrt(35.0_dp / 3.0_dp) / 4.0_dp

    math(8, 5)  = sqrt(5.0_dp / 3.0_dp)
    math(17, 5) = -sqrt(5.0_dp / 12.0_dp)
    math(10, 5) = -sqrt(5.0_dp / 12.0_dp)

    math(16, 6) = sqrt(5.0_dp / 6.0_dp)
    math(9, 6)  = -sqrt(1.5_dp)
    math(21, 6) = -sqrt(17.5_dp) / 8.0_dp
    math(11, 6) = sqrt(17.5_dp) / 8.0_dp
    math(18, 6) = sqrt(5.0_dp / 6.0_dp) / 4.0_dp

    math(4, 7)  = -sqrt(5.0_dp / 6.0_dp)
    math(13, 7) = sqrt(1.5_dp)
    math(20, 7) = -sqrt(17.5_dp) / 8.0_dp
    math(6, 7)  = sqrt(17.5_dp) / 8.0_dp
    math(15, 7) = -sqrt(5.0_dp / 6.0_dp) / 4.0_dp

    math(19, 8) = sqrt(35.0_dp) / 8.0_dp
    math(5, 8)  = sqrt(35.0_dp) / 8.0_dp
    math(14, 8) = -0.75_dp * sqrt(3.0_dp)

    math(17, 9) = sqrt(5.0_dp) / 2.0_dp
    math(10, 9) = -sqrt(5.0_dp) / 2.0_dp

    math(21, 10) = 3.0_dp / 8.0_dp * sqrt(3.5_dp)
    math(11, 10) = 5.0_dp / 8.0_dp * sqrt(3.5_dp)
    math(18, 10) = -1.25_dp * sqrt(1.5_dp)

    math(6, 11)  = 3.0_dp / 8.0_dp * sqrt(3.5_dp)
    math(20, 11) = 5.0_dp / 8.0_dp * sqrt(3.5_dp)
    math(15, 11) = -1.25_dp * sqrt(1.5_dp)
end subroutine eri_gensphcartab

!===============================================================================
! 3. Workspace Management & Environment Setup / Teardown
!===============================================================================
subroutine eri_work_init(work, max_L_in)
    type(eri_work_t), intent(inout) :: work
    integer, intent(in), optional :: max_L_in
    integer :: Lm, L2, max_ne, max_hrr, max_ncd, ld, le, lf, dim_d

    if (work%allocated_flag) call eri_work_free(work)

    Lm = MAX_L
    if (present(max_L_in)) Lm = min(MAX_L, max(0, max_L_in))
    L2 = 2 * Lm
    max_ne = 0
    do le = Lm, L2
        max_ne = max_ne + (le + 1) * (le + 2) / 2
    end do
    max_hrr = max_ne
    do ld = 1, Lm
        dim_d = (ld + 1) * (ld + 2) / 2
        le = 0
        do lf = Lm, L2 - ld
            le = le + (lf + 1) * (lf + 2) / 2
        end do
        max_hrr = max(max_hrr, le * dim_d)
    end do
    max_ncd = ((Lm + 1) * (Lm + 2) / 2)**2

    work%max_L   = Lm
    work%max_ne  = max_ne
    work%max_nf  = max_ne
    work%max_hrr = max(max_hrr, max_ncd)
    work%max_ncd = max_ncd

    allocate(work%Ix(MAX_RYS, 0:2*MAX_L, 0:2*MAX_L))
    allocate(work%Iy(MAX_RYS, 0:2*MAX_L, 0:2*MAX_L))
    allocate(work%Iz(MAX_RYS, 0:2*MAX_L, 0:2*MAX_L))
    allocate(work%e0f0(max_ne, max_ne))
    allocate(work%hrr0(max(max_ne, max_ncd), work%max_hrr))
    allocate(work%hrr1(max(max_ne, max_ncd), work%max_hrr))
    allocate(work%cd_e(max_ncd, max_ne))
    allocate(work%cart_ab(max_ncd, max_ncd))
    allocate(work%raw_q(max_ncd * max_ncd))
    allocate(work%tr_q(max_ncd * max_ncd))
    allocate(work%tmp1(max_ncd * max_ncd))
    allocate(work%tmp2(max_ncd * max_ncd))
    allocate(work%tmp3(max_ncd * max_ncd))
    work%allocated_flag = .true.
end subroutine eri_work_init

subroutine eri_work_free(work)
    type(eri_work_t), intent(inout) :: work
    if (.not. work%allocated_flag) return
    if (allocated(work%Ix))      deallocate(work%Ix)
    if (allocated(work%Iy))      deallocate(work%Iy)
    if (allocated(work%Iz))      deallocate(work%Iz)
    if (allocated(work%e0f0))    deallocate(work%e0f0)
    if (allocated(work%hrr0))    deallocate(work%hrr0)
    if (allocated(work%hrr1))    deallocate(work%hrr1)
    if (allocated(work%cd_e))    deallocate(work%cd_e)
    if (allocated(work%cart_ab)) deallocate(work%cart_ab)
    if (allocated(work%raw_q))   deallocate(work%raw_q)
    if (allocated(work%tr_q))    deallocate(work%tr_q)
    if (allocated(work%tmp1))    deallocate(work%tmp1)
    if (allocated(work%tmp2))    deallocate(work%tmp2)
    if (allocated(work%tmp3))    deallocate(work%tmp3)
    work%allocated_flag = .false.
end subroutine eri_work_free

subroutine eri_free(env)
    type(eri_env_t), intent(inout) :: env
    integer :: i

    if (allocated(env%shells)) then
        do i = 1, size(env%shells)
            if (allocated(env%shells(i)%exps))   deallocate(env%shells(i)%exps)
            if (allocated(env%shells(i)%coeffs)) deallocate(env%shells(i)%coeffs)
            if (allocated(env%shells(i)%Tmat))   deallocate(env%shells(i)%Tmat)
        end do
        deallocate(env%shells)
    end if
    if (allocated(env%pairs)) then
        do i = 1, size(env%pairs)
            if (allocated(env%pairs(i)%pp)) deallocate(env%pairs(i)%pp)
        end do
        deallocate(env%pairs)
    end if
    if (allocated(env%pair_idx))     deallocate(env%pair_idx)
    if (allocated(env%prim_to_ebas)) deallocate(env%prim_to_ebas)
    if (allocated(env%Q_mat))        deallocate(env%Q_mat)

    env%initialized  = .false.
    env%is_prim_only = .false.
    env%nbasis       = 0
    env%nshell       = 0
    env%npair        = 0
    env%max_L        = 0
    env%max_nprim    = 0
end subroutine eri_free

subroutine eri_init(env, pair_tol_in, ierr, show_prog_in)
    type(eri_env_t), intent(inout) :: env
    real(dp), intent(in), optional :: pair_tol_in
    integer, intent(out), optional :: ierr
    logical, intent(in), optional :: show_prog_in

    real(dp) :: conv5d6d(6, 5), conv7f10f(10, 7), conv9g15g(15, 9), conv11h21h(21, 11)
    real(dp) :: pair_tol, comp_scale(MAX_CART), c_ref, c_max
    real(dp) :: AB(3), AB2, mu, p, Kab, ovl_est, pre_base, qval, qmax_pair
    integer :: ish, jsh, ic_car, ic_act, ncar, nbas_sh, L, K, ip, jp, ib, iprog
    integer :: p_max, lx, ly, lz, cidx, m, npp, npair, n_keep, i, j, err_loc
    integer :: max_L_obs, max_np_obs, icen, ityp, done_cnt, last_pct, pct
    logical :: show_prog
    integer, allocatable :: canon_of(:), tmp_idx(:)
    logical, allocatable :: visited(:)
    type(eri_prim_pair_t), allocatable :: pp_tmp(:)
    type(eri_pair_t), allocatable :: pairs_tmp(:)
    type(eri_work_t) :: work_loc
    real(dp), allocatable :: q_buf(:)

    call eri_free(env)
    err_loc = 0
    pair_tol = 1.0e-14_dp
    if (present(pair_tol_in)) pair_tol = pair_tol_in
    show_prog = .false.
    if (present(show_prog_in)) show_prog = show_prog_in

    call ensure_math_init(0)

    if (allocated(CObasa) .and. nshell > 0 .and. allocated(shtype)) then
        !-----------------------------------------------------------------------
        ! Contracted basis mode (.fch, .mwfn, .molden, .gms)
        !-----------------------------------------------------------------------
        env%is_prim_only = .false.
        env%nshell = nshell
        env%nbasis = nbasis
        allocate(env%shells(nshell))

        iprog = 1
        if (ifiletype == 9) iprog = 2
        call eri_gensphcartab(iprog, conv5d6d, conv7f10f, conv9g15g, conv11h21h)

        ic_car = 1
        ic_act = 1
        max_L_obs  = 0
        max_np_obs = 0

        do ish = 1, nshell
            L = abs(shtype(ish))
            if (L > MAX_L) then
                err_loc = 1
                exit
            end if
            ncar = (L + 1) * (L + 2) / 2
            nbas_sh = shtype2nbas(shtype(ish))
            K = primend(ic_car) - primstart(ic_car) + 1

            max_L_obs  = max(max_L_obs, L)
            max_np_obs = max(max_np_obs, K)

            env%shells(ish)%center    = shcen(ish)
            env%shells(ish)%L         = L
            env%shells(ish)%nprim     = K
            env%shells(ish)%nbas      = nbas_sh
            env%shells(ish)%ncar      = ncar
            env%shells(ish)%bas_start = ic_act
            env%shells(ish)%bas_end   = ic_act + nbas_sh - 1
            env%shells(ish)%is_sph    = (shtype(ish) <= -2)
            env%shells(ish)%coord     = [ a(shcen(ish))%x, a(shcen(ish))%y, a(shcen(ish))%z ]

            allocate(env%shells(ish)%exps(K))
            allocate(env%shells(ish)%coeffs(K))
            allocate(env%shells(ish)%Tmat(ncar, nbas_sh))
            env%shells(ish)%Tmat = 0.0_dp

            p_max = 1
            c_max = -1.0_dp
            do ip = 1, K
                jp = primstart(ic_car) + ip - 1
                env%shells(ish)%exps(ip)   = b(jp)%exp
                env%shells(ish)%coeffs(ip) = primconnorm(jp)
                if (abs(primconnorm(jp)) > c_max) then
                    c_max = abs(primconnorm(jp))
                    p_max = ip
                end if
            end do
            c_ref = env%shells(ish)%coeffs(p_max)

            allocate(canon_of(ncar))
            do j = 1, ncar
                ib = ic_car + j - 1
                jp = primstart(ib)
                ityp = b(jp)%type
                lx = type2ix(ityp)
                ly = type2iy(ityp)
                lz = type2iz(ityp)
                canon_of(j) = cart_idx_map(lx, ly, lz)
                if (abs(c_ref) > 0.0_dp) then
                    comp_scale(j) = primconnorm(jp + p_max - 1) / c_ref
                else
                    comp_scale(j) = 1.0_dp
                end if
            end do

            if (.not. env%shells(ish)%is_sph) then
                do j = 1, ncar
                    env%shells(ish)%Tmat(canon_of(j), j) = comp_scale(j)
                end do
                env%shells(ish)%needs_trans = .false.
                if (L >= 2) then
                    env%shells(ish)%needs_trans = .true.
                else
                    do j = 1, ncar
                        if (canon_of(j) /= j .or. abs(comp_scale(j) - 1.0_dp) > 1.0e-14_dp) then
                            env%shells(ish)%needs_trans = .true.
                            exit
                        end if
                    end do
                end if
            else
                env%shells(ish)%needs_trans = .true.
                select case (L)
                case (2)
                    do m = 1, 5
                        do j = 1, 6
                            env%shells(ish)%Tmat(canon_of(j), m) = &
                                env%shells(ish)%Tmat(canon_of(j), m) + comp_scale(j) * conv5d6d(j, m)
                        end do
                    end do
                case (3)
                    do m = 1, 7
                        do j = 1, 10
                            env%shells(ish)%Tmat(canon_of(j), m) = &
                                env%shells(ish)%Tmat(canon_of(j), m) + comp_scale(j) * conv7f10f(j, m)
                        end do
                    end do
                case (4)
                    do m = 1, 9
                        do j = 1, 15
                            env%shells(ish)%Tmat(canon_of(j), m) = &
                                env%shells(ish)%Tmat(canon_of(j), m) + comp_scale(j) * conv9g15g(j, m)
                        end do
                    end do
                case (5)
                    do m = 1, 11
                        do j = 1, 21
                            env%shells(ish)%Tmat(canon_of(j), m) = &
                                env%shells(ish)%Tmat(canon_of(j), m) + comp_scale(j) * conv11h21h(j, m)
                        end do
                    end do
                end select
            end if

            deallocate(canon_of)
            ic_car = ic_car + ncar
            ic_act = ic_act + nbas_sh
        end do

    else if (nprims > 0 .and. allocated(b)) then
        !-----------------------------------------------------------------------
        ! Primitive-only fallback mode (.wfn, .wfx)
        ! Deduplicate identical (center, exp, L) into uncontracted Cartesian shells
        !-----------------------------------------------------------------------
        env%is_prim_only = .true.
        allocate(visited(nprims))
        allocate(env%prim_to_ebas(nprims))
        visited = .false.
        env%prim_to_ebas = 0

        allocate(env%shells(nprims))
        ish = 0
        ic_act = 1
        max_L_obs  = 0
        max_np_obs = 1

        do i = 1, nprims
            if (visited(i)) cycle
            ityp = b(i)%type
            L = type2ix(ityp) + type2iy(ityp) + type2iz(ityp)
            if (L > MAX_L) then
                err_loc = 1
                exit
            end if
            ish = ish + 1
            ncar = (L + 1) * (L + 2) / 2
            max_L_obs = max(max_L_obs, L)

            env%shells(ish)%center      = b(i)%center
            env%shells(ish)%L           = L
            env%shells(ish)%nprim       = 1
            env%shells(ish)%nbas        = ncar
            env%shells(ish)%ncar        = ncar
            env%shells(ish)%bas_start   = ic_act
            env%shells(ish)%bas_end     = ic_act + ncar - 1
            env%shells(ish)%is_sph      = .false.
            env%shells(ish)%needs_trans = .false.
            icen = b(i)%center
            env%shells(ish)%coord       = [ a(icen)%x, a(icen)%y, a(icen)%z ]
            allocate(env%shells(ish)%exps(1), env%shells(ish)%coeffs(1))
            allocate(env%shells(ish)%Tmat(ncar, ncar))
            env%shells(ish)%exps(1)   = b(i)%exp
            env%shells(ish)%coeffs(1) = 1.0_dp
            env%shells(ish)%Tmat = 0.0_dp
            do j = 1, ncar
                env%shells(ish)%Tmat(j, j) = 1.0_dp
            end do

            do j = i, nprims
                if (visited(j)) cycle
                if (b(j)%center == b(i)%center .and. abs(b(j)%exp - b(i)%exp) == 0.0_dp) then
                    lx = type2ix(b(j)%type)
                    ly = type2iy(b(j)%type)
                    lz = type2iz(b(j)%type)
                    if (lx + ly + lz == L) then
                        visited(j) = .true.
                        cidx = cart_idx_map(lx, ly, lz)
                        env%prim_to_ebas(j) = ic_act + cidx - 1
                    end if
                end if
            end do
            ic_act = ic_act + ncar
        end do
        deallocate(visited)

        if (err_loc == 0) then
            env%nshell = ish
            env%nbasis = ic_act - 1
            block
                type(eri_shell_t), allocatable :: sh_shrink(:)
                allocate(sh_shrink(env%nshell))
                sh_shrink = env%shells(1:env%nshell)
                deallocate(env%shells)
                call move_alloc(sh_shrink, env%shells)
            end block
        end if
    else
        err_loc = 2
    end if

    if (err_loc /= 0) then
        call eri_free(env)
        if (present(ierr)) ierr = err_loc
        return
    end if

    env%max_L     = max_L_obs
    env%max_nprim = max_np_obs
    call ensure_math_init(env%max_L)

    !---------------------------------------------------------------------------
    ! Build shell-pair list (ish >= jsh) and Cauchy-Schwarz matrix Q_mat
    !---------------------------------------------------------------------------
    npair = env%nshell * (env%nshell + 1) / 2
    allocate(pairs_tmp(npair))
    allocate(pp_tmp(env%max_nprim * env%max_nprim))
    allocate(env%Q_mat(env%nshell, env%nshell))
    allocate(env%pair_idx(env%nshell, env%nshell))
    env%Q_mat    = 0.0_dp
    env%pair_idx = 0

    n_keep = 0
    do ish = 1, env%nshell
        do jsh = 1, ish
            AB  = env%shells(ish)%coord - env%shells(jsh)%coord
            AB2 = dot_product(AB, AB)
            npp = 0
            do ip = 1, env%shells(ish)%nprim
                do jp = 1, env%shells(jsh)%nprim
                    p = env%shells(ish)%exps(ip) + env%shells(jsh)%exps(jp)
                    mu = env%shells(ish)%exps(ip) * env%shells(jsh)%exps(jp) / p
                    if (mu * AB2 > 60.0_dp) cycle
                    Kab = exp(-mu * AB2)
                    pre_base = env%shells(ish)%coeffs(ip) * env%shells(jsh)%coeffs(jp) * Kab
                    if (.not. env%is_prim_only) then
                        ovl_est = abs(pre_base) * (PI_DP / p)**1.5_dp * &
                                  max(1.0_dp, (0.5_dp / p)**(0.5_dp * real(env%shells(ish)%L + env%shells(jsh)%L, dp)))
                        if (ovl_est <= pair_tol) cycle
                    else
                        if (Kab <= pair_tol * 1.0e-2_dp) cycle
                    end if
                    npp = npp + 1
                    pp_tmp(npp)%p      = p
                    pp_tmp(npp)%inv_2p = 0.5_dp / p
                    pp_tmp(npp)%prefac = sqrt(2.0_dp) * (PI_DP**1.25_dp) * pre_base / p
                    pp_tmp(npp)%Pxyz   = (env%shells(ish)%exps(ip) * env%shells(ish)%coord + &
                                          env%shells(jsh)%exps(jp) * env%shells(jsh)%coord) / p
                    pp_tmp(npp)%PA     = pp_tmp(npp)%Pxyz - env%shells(ish)%coord
                    pp_tmp(npp)%PB     = pp_tmp(npp)%Pxyz - env%shells(jsh)%coord
                end do
            end do
            if (npp > 0) then
                n_keep = n_keep + 1
                pairs_tmp(n_keep)%ish = ish
                pairs_tmp(n_keep)%jsh = jsh
                pairs_tmp(n_keep)%npp = npp
                pairs_tmp(n_keep)%AB  = AB
                allocate(pairs_tmp(n_keep)%pp(npp))
                pairs_tmp(n_keep)%pp(1:npp) = pp_tmp(1:npp)
            end if
        end do
    end do
    deallocate(pp_tmp)

    env%npair = n_keep
    allocate(env%pairs(n_keep))
    env%pairs(1:n_keep) = pairs_tmp(1:n_keep)
    deallocate(pairs_tmp)

    ! Temporarily register unsorted pair_idx so eri_shell_quartet can run
    do i = 1, env%npair
        ish = env%pairs(i)%ish
        jsh = env%pairs(i)%jsh
        env%pair_idx(ish, jsh) = i
        env%pair_idx(jsh, ish) = i
    end do
    env%initialized = .true.

    ! Compute exact Cauchy-Schwarz diagonal bounds Q_{ij} = sqrt(max |(ij|ij)|)
    done_cnt = 0
    last_pct = 0
    if (show_prog) call showprog(0, 100)
    !$OMP PARALLEL PRIVATE(i, j, ish, jsh, ncar, q_buf, work_loc, qmax_pair, qval, pct) &
    !$OMP SHARED(env, show_prog, done_cnt, last_pct) NUM_THREADS(nthreads)
    call eri_work_init(work_loc, env%max_L)
    allocate(q_buf((MAX_CART * MAX_CART)**2))
    !$OMP DO SCHEDULE(dynamic)
    do i = 1, env%npair
        ish = env%pairs(i)%ish
        jsh = env%pairs(i)%jsh
        call eri_shell_quartet_pair(env, env%pairs(i), env%pairs(i), q_buf, work_loc, 0.0_dp, RS_FULL)
        ncar = (env%shells(ish)%nbas * env%shells(jsh)%nbas)**2
        qmax_pair = 0.0_dp
        do j = 1, ncar
            qval = abs(q_buf(j))
            if (qval > qmax_pair) qmax_pair = qval
        end do
        qval = sqrt(qmax_pair)
        env%pairs(i)%Q_val = qval
        env%Q_mat(ish, jsh) = qval
        env%Q_mat(jsh, ish) = qval
        if (show_prog) then
            !$OMP CRITICAL (eri_init_prog)
            done_cnt = done_cnt + 1
            pct = int((100_i8 * int(done_cnt, i8)) / int(max(1, env%npair), i8))
            if (pct > last_pct) then
                last_pct = pct
                call showprog(pct, 100)
            end if
            !$OMP END CRITICAL (eri_init_prog)
        end if
    end do
    !$OMP END DO
    deallocate(q_buf)
    call eri_work_free(work_loc)
    !$OMP END PARALLEL
    if (show_prog .and. last_pct < 100) call showprog(100, 100)

    ! Sort surviving pairs in descending order of Q_val for early Schwarz cutoff
    if (env%npair > 1) then
        allocate(tmp_idx(env%npair))
        do i = 1, env%npair
            tmp_idx(i) = i
        end do
        call sort_pair_idx_desc(env%pairs, tmp_idx, 1, env%npair)
        block
            type(eri_pair_t), allocatable :: sorted_p(:)
            allocate(sorted_p(env%npair))
            do i = 1, env%npair
                sorted_p(i) = env%pairs(tmp_idx(i))
            end do
            call move_alloc(sorted_p, env%pairs)
        end block
        deallocate(tmp_idx)
        env%pair_idx = 0
        do i = 1, env%npair
            ish = env%pairs(i)%ish
            jsh = env%pairs(i)%jsh
            env%pair_idx(ish, jsh) = i
            env%pair_idx(jsh, ish) = i
        end do
    end if

    if (present(ierr)) ierr = 0
end subroutine eri_init

recursive subroutine sort_pair_idx_desc(pairs, idx, lo, hi)
    type(eri_pair_t), intent(in) :: pairs(:)
    integer, intent(inout) :: idx(:)
    integer, intent(in) :: lo, hi
    integer :: i, j, tmp
    real(dp) :: pivot

    if (lo >= hi) return
    pivot = pairs(idx((lo + hi) / 2))%Q_val
    i = lo
    j = hi
    do
        do while (pairs(idx(i))%Q_val > pivot)
            i = i + 1
        end do
        do while (pairs(idx(j))%Q_val < pivot)
            j = j - 1
        end do
        if (i <= j) then
            tmp = idx(i)
            idx(i) = idx(j)
            idx(j) = tmp
            i = i + 1
            j = j - 1
        end if
        if (i > j) exit
    end do
    if (lo < j) call sort_pair_idx_desc(pairs, idx, lo, j)
    if (i < hi) call sort_pair_idx_desc(pairs, idx, i, hi)
end subroutine sort_pair_idx_desc

!===============================================================================
! 4. Specialized Contracted HGP/OS Kernels for L <= 1 (s, p)
!    Output is in canonical Cartesian order: out(ia, ib, ic, id)
!===============================================================================
subroutine eri_ssss(pab, pcd, out, omega, rs_mode)
    type(eri_pair_t), intent(in) :: pab, pcd
    real(dp), intent(out) :: out(1)
    real(dp), intent(in) :: omega
    integer, intent(in) :: rs_mode

    integer :: ip, jp
    real(dp) :: p, q, pq_sum, rho, PQ(3), T, pre, F0(0:0), sumv

    sumv = 0.0_dp
    do ip = 1, pab%npp
        p = pab%pp(ip)%p
        do jp = 1, pcd%npp
            q = pcd%pp(jp)%p
            pq_sum = p + q
            rho = p * q / pq_sum
            PQ = pab%pp(ip)%Pxyz - pcd%pp(jp)%Pxyz
            T = rho * (PQ(1)*PQ(1) + PQ(2)*PQ(2) + PQ(3)*PQ(3))
            pre = pab%pp(ip)%prefac * pcd%pp(jp)%prefac / sqrt(pq_sum)
            call eri_boys_eval_rs(0, T, rho, omega, rs_mode, F0)
            sumv = sumv + pre * F0(0)
        end do
    end do
    out(1) = sumv
end subroutine eri_ssss

! (ps|ss) with La=1, Lb=0, Lc=0, Ld=0
subroutine eri_psss(pab, pcd, swap_ab, out, omega, rs_mode)
    type(eri_pair_t), intent(in) :: pab, pcd
    logical, intent(in) :: swap_ab
    real(dp), intent(out) :: out(3)
    real(dp), intent(in) :: omega
    integer, intent(in) :: rs_mode

    integer :: ip, jp
    real(dp) :: p, q, pq_sum, rho, PQ(3), WP(3), PA(3), T, pre, F(0:1), s0, s1

    out = 0.0_dp
    do ip = 1, pab%npp
        p = pab%pp(ip)%p
        if (swap_ab) then
            PA = pab%pp(ip)%PB
        else
            PA = pab%pp(ip)%PA
        end if
        do jp = 1, pcd%npp
            q = pcd%pp(jp)%p
            pq_sum = p + q
            rho = p * q / pq_sum
            PQ = pab%pp(ip)%Pxyz - pcd%pp(jp)%Pxyz
            T = rho * (PQ(1)*PQ(1) + PQ(2)*PQ(2) + PQ(3)*PQ(3))
            pre = pab%pp(ip)%prefac * pcd%pp(jp)%prefac / sqrt(pq_sum)
            call eri_boys_eval_rs(1, T, rho, omega, rs_mode, F)
            s0 = pre * F(0)
            s1 = pre * F(1)
            WP = -(q / pq_sum) * PQ
            out(1) = out(1) + PA(1) * s0 + WP(1) * s1
            out(2) = out(2) + PA(2) * s0 + WP(2) * s1
            out(3) = out(3) + PA(3) * s0 + WP(3) * s1
        end do
    end do
end subroutine eri_psss

! (pp|ss) via HGP: contract (ps|ss) and (ds|ss), then HRR outside
subroutine eri_ppss(pab, pcd, out, omega, rs_mode)
    type(eri_pair_t), intent(in) :: pab, pcd
    real(dp), intent(out) :: out(3, 3)
    real(dp), intent(in) :: omega
    integer, intent(in) :: rs_mode

    integer :: ip, jp
    real(dp) :: p, q, pq_sum, rho, inv2p, rp, PQ(3), WP(3), PA(3), T, pre, F(0:2)
    real(dp) :: p0(3), p1(3), ps(3), ds(6), AB(3), tmp1

    ps = 0.0_dp
    ds = 0.0_dp
    do ip = 1, pab%npp
        p = pab%pp(ip)%p
        inv2p = pab%pp(ip)%inv_2p
        PA = pab%pp(ip)%PA
        do jp = 1, pcd%npp
            q = pcd%pp(jp)%p
            pq_sum = p + q
            rho = p * q / pq_sum
            rp = rho / p
            PQ = pab%pp(ip)%Pxyz - pcd%pp(jp)%Pxyz
            T = rho * (PQ(1)*PQ(1) + PQ(2)*PQ(2) + PQ(3)*PQ(3))
            pre = pab%pp(ip)%prefac * pcd%pp(jp)%prefac / sqrt(pq_sum)
            call eri_boys_eval_rs(2, T, rho, omega, rs_mode, F)
            F = F * pre
            WP = -rp * PQ

            p0 = PA * F(0) + WP * F(1)
            p1 = PA * F(1) + WP * F(2)
            ps = ps + p0

            tmp1 = inv2p * (F(0) - rp * F(1))
            ! Canonical d order: XX, XY, XZ, YY, YZ, ZZ
            ds(1) = ds(1) + PA(1) * p0(1) + WP(1) * p1(1) + tmp1
            ds(2) = ds(2) + PA(1) * p0(2) + WP(1) * p1(2)
            ds(3) = ds(3) + PA(1) * p0(3) + WP(1) * p1(3)
            ds(4) = ds(4) + PA(2) * p0(2) + WP(2) * p1(2) + tmp1
            ds(5) = ds(5) + PA(2) * p0(3) + WP(2) * p1(3)
            ds(6) = ds(6) + PA(3) * p0(3) + WP(3) * p1(3) + tmp1
        end do
    end do

    AB = pab%AB
    ! (a, b) = (a+1_b, 0) + AB(b) * (a, 0)
    out(1, 1) = ds(1) + AB(1) * ps(1)
    out(1, 2) = ds(2) + AB(2) * ps(1)
    out(1, 3) = ds(3) + AB(3) * ps(1)
    out(2, 1) = ds(2) + AB(1) * ps(2)
    out(2, 2) = ds(4) + AB(2) * ps(2)
    out(2, 3) = ds(5) + AB(3) * ps(2)
    out(3, 1) = ds(3) + AB(1) * ps(3)
    out(3, 2) = ds(5) + AB(2) * ps(3)
    out(3, 3) = ds(6) + AB(3) * ps(3)
end subroutine eri_ppss

! (ps|ps) with swap_ab and swap_cd flags
subroutine eri_psps(pab, pcd, swap_ab, swap_cd, out, omega, rs_mode)
    type(eri_pair_t), intent(in) :: pab, pcd
    logical, intent(in) :: swap_ab, swap_cd
    real(dp), intent(out) :: out(3, 3)
    real(dp), intent(in) :: omega
    integer, intent(in) :: rs_mode

    integer :: ip, jp
    real(dp) :: p, q, pq_sum, rho, inv2pq, PQ(3), WP(3), WQ(3), PA(3), QC(3), T, pre, F(0:2)
    real(dp) :: p0(3), p1(3), diag

    out = 0.0_dp
    do ip = 1, pab%npp
        p = pab%pp(ip)%p
        if (swap_ab) then
            PA = pab%pp(ip)%PB
        else
            PA = pab%pp(ip)%PA
        end if
        do jp = 1, pcd%npp
            q = pcd%pp(jp)%p
            if (swap_cd) then
                QC = pcd%pp(jp)%PB
            else
                QC = pcd%pp(jp)%PA
            end if
            pq_sum = p + q
            rho = p * q / pq_sum
            inv2pq = 0.5_dp / pq_sum
            PQ = pab%pp(ip)%Pxyz - pcd%pp(jp)%Pxyz
            T = rho * (PQ(1)*PQ(1) + PQ(2)*PQ(2) + PQ(3)*PQ(3))
            pre = pab%pp(ip)%prefac * pcd%pp(jp)%prefac / sqrt(pq_sum)
            call eri_boys_eval_rs(2, T, rho, omega, rs_mode, F)
            F = F * pre
            WP = -(q / pq_sum) * PQ
            WQ =  (p / pq_sum) * PQ

            p0 = PA * F(0) + WP * F(1)
            p1 = PA * F(1) + WP * F(2)
            diag = inv2pq * F(1)

            out(1, 1) = out(1, 1) + QC(1) * p0(1) + WQ(1) * p1(1) + diag
            out(2, 1) = out(2, 1) + QC(1) * p0(2) + WQ(1) * p1(2)
            out(3, 1) = out(3, 1) + QC(1) * p0(3) + WQ(1) * p1(3)
            out(1, 2) = out(1, 2) + QC(2) * p0(1) + WQ(2) * p1(1)
            out(2, 2) = out(2, 2) + QC(2) * p0(2) + WQ(2) * p1(2) + diag
            out(3, 2) = out(3, 2) + QC(2) * p0(3) + WQ(2) * p1(3)
            out(1, 3) = out(1, 3) + QC(3) * p0(1) + WQ(3) * p1(1)
            out(2, 3) = out(2, 3) + QC(3) * p0(2) + WQ(3) * p1(2)
            out(3, 3) = out(3, 3) + QC(3) * p0(3) + WQ(3) * p1(3) + diag
        end do
    end do
end subroutine eri_psps

! (pp|ps) via HGP: contract (ps|ps) and (ds|ps), then Bra HRR outside
subroutine eri_ppps(pab, pcd, swap_cd, out, omega, rs_mode)
    type(eri_pair_t), intent(in) :: pab, pcd
    logical, intent(in) :: swap_cd
    real(dp), intent(out) :: out(3, 3, 3) ! (a, b, c)
    real(dp), intent(in) :: omega
    integer, intent(in) :: rs_mode

    integer :: ip, jp, k
    real(dp) :: p, q, pq_sum, rho, inv2p, inv2pq, rp, PQ(3), WP(3), WQ(3), PA(3), QC(3)
    real(dp) :: T, pre, F(0:3), AB(3)
    real(dp) :: p0(3), p1(3), p2(3), d0(6), d1(6)
    real(dp) :: ps_ps(3, 3), ds_ps(6, 3), t1, t2

    ps_ps = 0.0_dp
    ds_ps = 0.0_dp
    do ip = 1, pab%npp
        p = pab%pp(ip)%p
        inv2p = pab%pp(ip)%inv_2p
        PA = pab%pp(ip)%PA
        do jp = 1, pcd%npp
            q = pcd%pp(jp)%p
            if (swap_cd) then
                QC = pcd%pp(jp)%PB
            else
                QC = pcd%pp(jp)%PA
            end if
            pq_sum = p + q
            rho = p * q / pq_sum
            rp = rho / p
            inv2pq = 0.5_dp / pq_sum
            PQ = pab%pp(ip)%Pxyz - pcd%pp(jp)%Pxyz
            T = rho * (PQ(1)*PQ(1) + PQ(2)*PQ(2) + PQ(3)*PQ(3))
            pre = pab%pp(ip)%prefac * pcd%pp(jp)%prefac / sqrt(pq_sum)
            call eri_boys_eval_rs(3, T, rho, omega, rs_mode, F)
            F = F * pre
            WP = -rp * PQ
            WQ = (p / pq_sum) * PQ

            p0 = PA * F(0) + WP * F(1)
            p1 = PA * F(1) + WP * F(2)
            p2 = PA * F(2) + WP * F(3)

            t1 = inv2p * (F(0) - rp * F(1))
            t2 = inv2p * (F(1) - rp * F(2))

            d0(1) = PA(1)*p0(1) + WP(1)*p1(1) + t1
            d0(2) = PA(1)*p0(2) + WP(1)*p1(2)
            d0(3) = PA(1)*p0(3) + WP(1)*p1(3)
            d0(4) = PA(2)*p0(2) + WP(2)*p1(2) + t1
            d0(5) = PA(2)*p0(3) + WP(2)*p1(3)
            d0(6) = PA(3)*p0(3) + WP(3)*p1(3) + t1

            d1(1) = PA(1)*p1(1) + WP(1)*p2(1) + t2
            d1(2) = PA(1)*p1(2) + WP(1)*p2(2)
            d1(3) = PA(1)*p1(3) + WP(1)*p2(3)
            d1(4) = PA(2)*p1(2) + WP(2)*p2(2) + t2
            d1(5) = PA(2)*p1(3) + WP(2)*p2(3)
            d1(6) = PA(3)*p1(3) + WP(3)*p2(3) + t2

            do k = 1, 3
                ps_ps(:, k) = ps_ps(:, k) + QC(k) * p0 + WQ(k) * p1
                ps_ps(k, k) = ps_ps(k, k) + inv2pq * F(1)
                ds_ps(:, k) = ds_ps(:, k) + QC(k) * d0 + WQ(k) * d1
            end do
            ! + (d_ab s | p_k s) term: N_k(a) * (2*(p+q))^-1 * (a - 1_k, s | s s)^(1)
            ds_ps(1, 1) = ds_ps(1, 1) + 2.0_dp * inv2pq * p1(1)
            ds_ps(2, 1) = ds_ps(2, 1) + inv2pq * p1(2)
            ds_ps(3, 1) = ds_ps(3, 1) + inv2pq * p1(3)
            ds_ps(2, 2) = ds_ps(2, 2) + inv2pq * p1(1)
            ds_ps(4, 2) = ds_ps(4, 2) + 2.0_dp * inv2pq * p1(2)
            ds_ps(5, 2) = ds_ps(5, 2) + inv2pq * p1(3)
            ds_ps(3, 3) = ds_ps(3, 3) + inv2pq * p1(1)
            ds_ps(5, 3) = ds_ps(5, 3) + inv2pq * p1(2)
            ds_ps(6, 3) = ds_ps(6, 3) + 2.0_dp * inv2pq * p1(3)
        end do
    end do

    AB = pab%AB
    do k = 1, 3
        out(1, 1, k) = ds_ps(1, k) + AB(1) * ps_ps(1, k)
        out(1, 2, k) = ds_ps(2, k) + AB(2) * ps_ps(1, k)
        out(1, 3, k) = ds_ps(3, k) + AB(3) * ps_ps(1, k)
        out(2, 1, k) = ds_ps(2, k) + AB(1) * ps_ps(2, k)
        out(2, 2, k) = ds_ps(4, k) + AB(2) * ps_ps(2, k)
        out(2, 3, k) = ds_ps(5, k) + AB(3) * ps_ps(2, k)
        out(3, 1, k) = ds_ps(3, k) + AB(1) * ps_ps(3, k)
        out(3, 2, k) = ds_ps(5, k) + AB(2) * ps_ps(3, k)
        out(3, 3, k) = ds_ps(6, k) + AB(3) * ps_ps(3, k)
    end do
end subroutine eri_ppps

! (pp|pp) via HGP: contract (ps|ps), (ds|ps), (ps|ds), (ds|ds), then HRR outside
subroutine eri_pppp(pab, pcd, out, omega, rs_mode)
    type(eri_pair_t), intent(in) :: pab, pcd
    real(dp), intent(out) :: out(3, 3, 3, 3) ! (a, b, c, d)
    real(dp), intent(in) :: omega
    integer, intent(in) :: rs_mode

    integer :: ip, jp, k, idx_d, ia, ib, ic, id
    real(dp) :: p, q, pq_sum, rho, inv2p, inv2q, inv2pq, rp, rq
    real(dp) :: PQ(3), WP(3), WQ(3), PA(3), QC(3), T, pre, F(0:4), AB(3), CD(3)
    real(dp) :: p0(3), p1(3), p2(3), p3(3)
    real(dp) :: d0(6), d1(6), d2(6)
    real(dp) :: sp0(3), sp1(3), sd0(6)
    real(dp) :: pp0(3, 3), pp1(3, 3), dp0(6, 3), dp1(6, 3)
    real(dp) :: c_psps(3, 3), c_dsps(6, 3), c_psds(3, 6), c_dsds(6, 6)
    real(dp) :: e_pp(3, 3, 3), d_pp(6, 3, 3), t1, t2, t3
    integer, parameter :: d_i1(6) = [1, 1, 1, 2, 2, 3]
    integer, parameter :: d_i2(6) = [1, 2, 3, 2, 3, 3]
    integer, parameter :: d_map(3, 3) = reshape([1, 2, 3, 2, 4, 5, 3, 5, 6], [3, 3])

    c_psps = 0.0_dp
    c_dsps = 0.0_dp
    c_psds = 0.0_dp
    c_dsds = 0.0_dp

    do ip = 1, pab%npp
        p = pab%pp(ip)%p
        inv2p = pab%pp(ip)%inv_2p
        PA = pab%pp(ip)%PA
        do jp = 1, pcd%npp
            q = pcd%pp(jp)%p
            inv2q = pcd%pp(jp)%inv_2p
            QC = pcd%pp(jp)%PA
            pq_sum = p + q
            rho = p * q / pq_sum
            rp = rho / p
            rq = rho / q
            inv2pq = 0.5_dp / pq_sum
            PQ = pab%pp(ip)%Pxyz - pcd%pp(jp)%Pxyz
            T = rho * (PQ(1)*PQ(1) + PQ(2)*PQ(2) + PQ(3)*PQ(3))
            pre = pab%pp(ip)%prefac * pcd%pp(jp)%prefac / sqrt(pq_sum)
            call eri_boys_eval_rs(4, T, rho, omega, rs_mode, F)
            F = F * pre
            WP = -rp * PQ
            WQ =  rq * PQ

            ! (p0|s0)^(m), m=0..3
            p0 = PA * F(0) + WP * F(1)
            p1 = PA * F(1) + WP * F(2)
            p2 = PA * F(2) + WP * F(3)
            p3 = PA * F(3) + WP * F(4)

            ! (d0|s0)^(m), m=0..2
            t1 = inv2p * (F(0) - rp * F(1))
            t2 = inv2p * (F(1) - rp * F(2))
            t3 = inv2p * (F(2) - rp * F(3))
            do idx_d = 1, 6
                ia = d_i1(idx_d); ib = d_i2(idx_d)
                d0(idx_d) = PA(ia)*p0(ib) + WP(ia)*p1(ib)
                d1(idx_d) = PA(ia)*p1(ib) + WP(ia)*p2(ib)
                d2(idx_d) = PA(ia)*p2(ib) + WP(ia)*p3(ib)
                if (ia == ib) then
                    d0(idx_d) = d0(idx_d) + t1
                    d1(idx_d) = d1(idx_d) + t2
                    d2(idx_d) = d2(idx_d) + t3
                end if
            end do

            ! (s0|p0)^(m), m=0..1 and (s0|d0)^(0)
            sp0 = QC * F(0) + WQ * F(1)
            sp1 = QC * F(1) + WQ * F(2)
            t1 = inv2q * (F(0) - rq * F(1))
            do idx_d = 1, 6
                ic = d_i1(idx_d); id = d_i2(idx_d)
                sd0(idx_d) = QC(ic)*sp0(id) + WQ(ic)*sp1(id)
                if (ic == id) sd0(idx_d) = sd0(idx_d) + t1
            end do

            ! (p0|p0)^(m), m=0..1
            do k = 1, 3
                pp0(:, k) = QC(k) * p0 + WQ(k) * p1
                pp1(:, k) = QC(k) * p1 + WQ(k) * p2
                pp0(k, k) = pp0(k, k) + inv2pq * F(1)
                pp1(k, k) = pp1(k, k) + inv2pq * F(2)
            end do
            c_psps = c_psps + pp0

            ! (d0|p0)^(m), m=0..1
            do k = 1, 3
                dp0(:, k) = QC(k) * d0 + WQ(k) * d1
                dp1(:, k) = QC(k) * d1 + WQ(k) * d2
            end do
            dp0(1,1) = dp0(1,1) + 2.0_dp*inv2pq*p1(1); dp1(1,1) = dp1(1,1) + 2.0_dp*inv2pq*p2(1)
            dp0(2,1) = dp0(2,1) +        inv2pq*p1(2); dp1(2,1) = dp1(2,1) +        inv2pq*p2(2)
            dp0(3,1) = dp0(3,1) +        inv2pq*p1(3); dp1(3,1) = dp1(3,1) +        inv2pq*p2(3)
            dp0(2,2) = dp0(2,2) +        inv2pq*p1(1); dp1(2,2) = dp1(2,2) +        inv2pq*p2(1)
            dp0(4,2) = dp0(4,2) + 2.0_dp*inv2pq*p1(2); dp1(4,2) = dp1(4,2) + 2.0_dp*inv2pq*p2(2)
            dp0(5,2) = dp0(5,2) +        inv2pq*p1(3); dp1(5,2) = dp1(5,2) +        inv2pq*p2(3)
            dp0(3,3) = dp0(3,3) +        inv2pq*p1(1); dp1(3,3) = dp1(3,3) +        inv2pq*p2(1)
            dp0(5,3) = dp0(5,3) +        inv2pq*p1(2); dp1(5,3) = dp1(5,3) +        inv2pq*p2(2)
            dp0(6,3) = dp0(6,3) + 2.0_dp*inv2pq*p1(3); dp1(6,3) = dp1(6,3) + 2.0_dp*inv2pq*p2(3)
            c_dsps = c_dsps + dp0

            ! (p0|d0)^(0)
            do idx_d = 1, 6
                ic = d_i1(idx_d); id = d_i2(idx_d)
                c_psds(:, idx_d) = c_psds(:, idx_d) + QC(ic)*pp0(:, id) + WQ(ic)*pp1(:, id)
                c_psds(ic, idx_d) = c_psds(ic, idx_d) + inv2pq * sp1(id)
                if (ic == id) then
                    c_psds(:, idx_d) = c_psds(:, idx_d) + inv2q * (p0 - rq * p1)
                end if
            end do

            ! (d0|d0)^(0)
            do idx_d = 1, 6
                ic = d_i1(idx_d); id = d_i2(idx_d)
                c_dsds(:, idx_d) = c_dsds(:, idx_d) + QC(ic)*dp0(:, id) + WQ(ic)*dp1(:, id)
                if (ic == id) then
                    c_dsds(:, idx_d) = c_dsds(:, idx_d) + inv2q * (d0 - rq * d1)
                end if
                ! + N_ic(a) * inv2pq * (a - 1_ic, 0 | id, 0)^(1)
                c_dsds(d_map(ic, 1), idx_d) = c_dsds(d_map(ic, 1), idx_d) + &
                    merge(2.0_dp, 1.0_dp, ic == 1) * inv2pq * pp1(1, id)
                c_dsds(d_map(ic, 2), idx_d) = c_dsds(d_map(ic, 2), idx_d) + &
                    merge(2.0_dp, 1.0_dp, ic == 2) * inv2pq * pp1(2, id)
                c_dsds(d_map(ic, 3), idx_d) = c_dsds(d_map(ic, 3), idx_d) + &
                    merge(2.0_dp, 1.0_dp, ic == 3) * inv2pq * pp1(3, id)
            end do
        end do
    end do

    ! Ket HRR outside contraction: (e, 0 | c, d) = (e, 0 | c+1_d, 0) + CD(d) * (e, 0 | c, 0)
    CD = pcd%AB
    do ic = 1, 3
        do id = 1, 3
            idx_d = d_map(ic, id)
            e_pp(:, ic, id) = c_psds(:, idx_d) + CD(id) * c_psps(:, ic)
            d_pp(:, ic, id) = c_dsds(:, idx_d) + CD(id) * c_dsps(:, ic)
        end do
    end do

    ! Bra HRR outside contraction: (a, b | c, d) = (a+1_b, 0 | c, d) + AB(b) * (a, 0 | c, d)
    AB = pab%AB
    do id = 1, 3
        do ic = 1, 3
            do ia = 1, 3
                do ib = 1, 3
                    out(ia, ib, ic, id) = d_pp(d_map(ia, ib), ic, id) + AB(ib) * e_pp(ia, ic, id)
                end do
            end do
        end do
    end do
end subroutine eri_pppp

!===============================================================================
! 5. General Contracted Rys + Outside-Contraction HRR Kernel (all L <= 5)
!===============================================================================
subroutine build_1d_rys_tables(Lab, Lcd, nrys, u, PA, QC, PQ, p, q, Ix, Iy, Iz)
    integer, intent(in) :: Lab, Lcd, nrys
    real(dp), intent(in) :: u(nrys), PA(3), QC(3), PQ(3), p, q
    real(dp), intent(inout) :: Ix(MAX_RYS, 0:2*MAX_L, 0:2*MAX_L)
    real(dp), intent(inout) :: Iy(MAX_RYS, 0:2*MAX_L, 0:2*MAX_L)
    real(dp), intent(inout) :: Iz(MAX_RYS, 0:2*MAX_L, 0:2*MAX_L)

    real(dp) :: rho, pq_sum, inv2p, inv2q, inv2pq, rp, rq
    real(dp) :: B10(nrys), B01(nrys), B00(nrys)
    real(dp) :: C00x(nrys), Cp00x(nrys), C00y(nrys), Cp00y(nrys), C00z(nrys), Cp00z(nrys)
    integer :: r

    pq_sum = p + q
    rho = p * q / pq_sum
    inv2p = 0.5_dp / p
    inv2q = 0.5_dp / q
    inv2pq = 0.5_dp / pq_sum
    rp = rho / p
    rq = rho / q

    do r = 1, nrys
        B10(r)   = inv2p * (1.0_dp - rp * u(r))
        B01(r)   = inv2q * (1.0_dp - rq * u(r))
        B00(r)   = inv2pq * u(r)
        C00x(r)  = PA(1) - rp * PQ(1) * u(r)
        Cp00x(r) = QC(1) + rq * PQ(1) * u(r)
        C00y(r)  = PA(2) - rp * PQ(2) * u(r)
        Cp00y(r) = QC(2) + rq * PQ(2) * u(r)
        C00z(r)  = PA(3) - rp * PQ(3) * u(r)
        Cp00z(r) = QC(3) + rq * PQ(3) * u(r)
    end do

    call fill_1d_rys_axis(Lab, Lcd, nrys, C00x, Cp00x, B10, B01, B00, Ix)
    call fill_1d_rys_axis(Lab, Lcd, nrys, C00y, Cp00y, B10, B01, B00, Iy)
    call fill_1d_rys_axis(Lab, Lcd, nrys, C00z, Cp00z, B10, B01, B00, Iz)
end subroutine build_1d_rys_tables

subroutine fill_1d_rys_axis(Lab, Lcd, nrys, C00, Cp00, B10, B01, B00, Iarr)
    integer, intent(in) :: Lab, Lcd, nrys
    real(dp), intent(in) :: C00(nrys), Cp00(nrys), B10(nrys), B01(nrys), B00(nrys)
    real(dp), intent(inout) :: Iarr(MAX_RYS, 0:2*MAX_L, 0:2*MAX_L)
    integer :: r, e, f

    Iarr(1:nrys, 0, 0) = 1.0_dp

    if (Lcd >= 1) then
        Iarr(1:nrys, 0, 1) = Cp00(1:nrys)
        do f = 1, Lcd - 1
            do r = 1, nrys
                Iarr(r, 0, f + 1) = Cp00(r) * Iarr(r, 0, f) + real(f, dp) * B01(r) * Iarr(r, 0, f - 1)
            end do
        end do
    end if

    if (Lab >= 1) then
        Iarr(1:nrys, 1, 0) = C00(1:nrys)
        do f = 1, Lcd
            do r = 1, nrys
                Iarr(r, 1, f) = C00(r) * Iarr(r, 0, f) + real(f, dp) * B00(r) * Iarr(r, 0, f - 1)
            end do
        end do
        do e = 1, Lab - 1
            do r = 1, nrys
                Iarr(r, e + 1, 0) = C00(r) * Iarr(r, e, 0) + real(e, dp) * B10(r) * Iarr(r, e - 1, 0)
            end do
            do f = 1, Lcd
                do r = 1, nrys
                    Iarr(r, e + 1, f) = C00(r) * Iarr(r, e, f) + real(e, dp) * B10(r) * Iarr(r, e - 1, f) + &
                                        real(f, dp) * B00(r) * Iarr(r, e, f - 1)
                end do
            end do
        end do
    end if
end subroutine fill_1d_rys_axis

! Generic HRR transfer along second index: (M | e, 0), |e| in [L1, L1+L2] -> (M | a, b)
subroutine hrr_transfer(M, L1, L2, R12, inp, ld_inp, work_buf0, work_buf1, out, ld_out)
    integer, intent(in) :: M, L1, L2, ld_inp, ld_out
    real(dp), intent(in) :: R12(3), inp(ld_inp, *)
    real(dp), intent(inout) :: work_buf0(:, :), work_buf1(:, :)
    real(dp), intent(out) :: out(ld_out, *)

    integer :: lb, le, ie, ib, n_e, n_b, n_b_next
    integer :: off_e(0:2*MAX_L), off_next(0:2*MAX_L)
    integer :: ex, ey, ez, bx, by, bz, xi, e_plus, src1, src2, dst, idx
    integer :: nb_prev

    ! Copy input (lb = 0)
    n_e = 0
    do le = L1, L1 + L2
        n_e = n_e + ncart_of_L(le)
    end do
    if (L2 == 0) then
        out(1:M, 1:n_e) = inp(1:M, 1:n_e)
        return
    end if
    work_buf0(1:M, 1:n_e) = inp(1:M, 1:n_e)

    do lb = 0, L2 - 1
        n_b = ncart_of_L(lb)
        n_b_next = ncart_of_L(lb + 1)

        ! Offsets of le blocks in source (lb) and target (lb + 1)
        idx = 1
        do le = L1, L1 + L2 - lb
            off_e(le) = idx
            idx = idx + ncart_of_L(le) * n_b
        end do
        idx = 1
        do le = L1, L1 + L2 - lb - 1
            off_next(le) = idx
            idx = idx + ncart_of_L(le) * n_b_next
        end do

        do le = L1, L1 + L2 - lb - 1
            do ib = 1, n_b_next
                bx = cart_lx(ib, lb + 1)
                by = cart_ly(ib, lb + 1)
                bz = cart_lz(ib, lb + 1)
                if (bx > 0) then
                    xi = 1
                    nb_prev = cart_idx_map(bx - 1, by, bz)
                else if (by > 0) then
                    xi = 2
                    nb_prev = cart_idx_map(bx, by - 1, bz)
                else
                    xi = 3
                    nb_prev = cart_idx_map(bx, by, bz - 1)
                end if

                do ie = 1, ncart_of_L(le)
                    ex = cart_lx(ie, le)
                    ey = cart_ly(ie, le)
                    ez = cart_lz(ie, le)
                    if (xi == 1) then
                        e_plus = cart_idx_map(ex + 1, ey, ez)
                    else if (xi == 2) then
                        e_plus = cart_idx_map(ex, ey + 1, ez)
                    else
                        e_plus = cart_idx_map(ex, ey, ez + 1)
                    end if

                    src1 = off_e(le + 1) + (nb_prev - 1) * ncart_of_L(le + 1) + e_plus - 1
                    src2 = off_e(le)     + (nb_prev - 1) * ncart_of_L(le)     + ie     - 1
                    dst  = off_next(le)  + (ib      - 1) * ncart_of_L(le)     + ie     - 1

                    if (mod(lb, 2) == 0) then
                        work_buf1(1:M, dst) = work_buf0(1:M, src1) + R12(xi) * work_buf0(1:M, src2)
                    else
                        work_buf0(1:M, dst) = work_buf1(1:M, src1) + R12(xi) * work_buf1(1:M, src2)
                    end if
                end do
            end do
        end do
    end do

    idx = ncart_of_L(L1) * ncart_of_L(L2)
    if (mod(L2, 2) == 1) then
        out(1:M, 1:idx) = work_buf1(1:M, 1:idx)
    else
        out(1:M, 1:idx) = work_buf0(1:M, 1:idx)
    end if
end subroutine hrr_transfer

! General contracted Rys + HRR Cartesian kernel for arbitrary La, Lb, Lc, Ld <= 5
subroutine eri_general_cart_L(La, Lb, Lc, Ld, pab, pcd, swap_ab, swap_cd, out, work, omega, rs_mode)
    integer, intent(in) :: La, Lb, Lc, Ld
    type(eri_pair_t), intent(in) :: pab, pcd
    logical, intent(in) :: swap_ab, swap_cd
    real(dp), intent(out) :: out(*)
    type(eri_work_t), intent(inout) :: work
    real(dp), intent(in) :: omega
    integer, intent(in) :: rs_mode

    integer :: Lab, Lcd, nrys, na, nb, nc, nd, ncd, nab, ne_tot, nf_tot
    integer :: ip, jp, le, lf, ie, jf, idx_e, idx_f, r
    integer :: ex, ey, ez, fx, fy, fz, ia, ib, ic, id, dst, src
    integer :: e_lx(300), e_ly(300), e_lz(300)
    integer :: f_lx(300), f_ly(300), f_lz(300)
    real(dp) :: AB(3), CD(3), p, q, pq_sum, rho, PQ(3), PA(3), QC(3), T, pre
    real(dp) :: theta, sq_theta, u_raw(MAX_RYS), w_raw(MAX_RYS), u_eff(MAX_RYS), w_eff(MAX_RYS)
    real(dp) :: val

    Lab = La + Lb
    Lcd = Lc + Ld
    nrys = (Lab + Lcd) / 2 + 1
    na = ncart_of_L(La)
    nb = ncart_of_L(Lb)
    nc = ncart_of_L(Lc)
    nd = ncart_of_L(Ld)
    nab = na * nb
    ncd = nc * nd

    if (swap_ab) then
        AB = -pab%AB
    else
        AB = pab%AB
    end if
    if (swap_cd) then
        CD = -pcd%AB
    else
        CD = pcd%AB
    end if

    ne_tot = 0
    do le = La, Lab
        do ie = 1, ncart_of_L(le)
            ne_tot = ne_tot + 1
            e_lx(ne_tot) = cart_lx(ie, le)
            e_ly(ne_tot) = cart_ly(ie, le)
            e_lz(ne_tot) = cart_lz(ie, le)
        end do
    end do

    nf_tot = 0
    do lf = Lc, Lcd
        do jf = 1, ncart_of_L(lf)
            nf_tot = nf_tot + 1
            f_lx(nf_tot) = cart_lx(jf, lf)
            f_ly(nf_tot) = cart_ly(jf, lf)
            f_lz(nf_tot) = cart_lz(jf, lf)
        end do
    end do

    work%e0f0(1:ne_tot, 1:nf_tot) = 0.0_dp

    do ip = 1, pab%npp
        p = pab%pp(ip)%p
        if (swap_ab) then
            PA = pab%pp(ip)%PB
        else
            PA = pab%pp(ip)%PA
        end if
        do jp = 1, pcd%npp
            q = pcd%pp(jp)%p
            if (swap_cd) then
                QC = pcd%pp(jp)%PB
            else
                QC = pcd%pp(jp)%PA
            end if
            pq_sum = p + q
            pre = pab%pp(ip)%prefac * pcd%pp(jp)%prefac / sqrt(pq_sum)
            if (abs(pre) <= 1.0e-35_dp) cycle

            rho = p * q / pq_sum
            PQ = pab%pp(ip)%Pxyz - pcd%pp(jp)%Pxyz
            T = rho * (PQ(1)*PQ(1) + PQ(2)*PQ(2) + PQ(3)*PQ(3))

            if (rs_mode == RS_FULL .or. omega <= 0.0_dp) then
                call eri_rys_roots_weights(nrys, T, u_raw(1:nrys), w_raw(1:nrys))
                call build_1d_rys_tables(Lab, Lcd, nrys, u_raw(1:nrys), PA, QC, PQ, p, q, work%Ix, work%Iy, work%Iz)
                do fz = 0, Lcd
                    do ez = 0, Lab
                        do r = 1, nrys
                            work%Iz(r, ez, fz) = work%Iz(r, ez, fz) * (pre * w_raw(r))
                        end do
                    end do
                end do
                do idx_f = 1, nf_tot
                    fx = f_lx(idx_f); fy = f_ly(idx_f); fz = f_lz(idx_f)
                    do idx_e = 1, ne_tot
                        ex = e_lx(idx_e); ey = e_ly(idx_e); ez = e_lz(idx_e)
                        val = 0.0_dp
                        do r = 1, nrys
                            val = val + work%Ix(r, ex, fx) * work%Iy(r, ey, fy) * work%Iz(r, ez, fz)
                        end do
                        work%e0f0(idx_e, idx_f) = work%e0f0(idx_e, idx_f) + val
                    end do
                end do

            else if (rs_mode == RS_LR) then
                theta = (omega * omega) / (omega * omega + rho)
                sq_theta = sqrt(theta)
                call eri_rys_roots_weights(nrys, theta * T, u_raw(1:nrys), w_raw(1:nrys))
                u_eff(1:nrys) = theta * u_raw(1:nrys)
                w_eff(1:nrys) = (pre * sq_theta) * w_raw(1:nrys)
                call build_1d_rys_tables(Lab, Lcd, nrys, u_eff(1:nrys), PA, QC, PQ, p, q, work%Ix, work%Iy, work%Iz)
                do fz = 0, Lcd
                    do ez = 0, Lab
                        do r = 1, nrys
                            work%Iz(r, ez, fz) = work%Iz(r, ez, fz) * w_eff(r)
                        end do
                    end do
                end do
                do idx_f = 1, nf_tot
                    fx = f_lx(idx_f); fy = f_ly(idx_f); fz = f_lz(idx_f)
                    do idx_e = 1, ne_tot
                        ex = e_lx(idx_e); ey = e_ly(idx_e); ez = e_lz(idx_e)
                        val = 0.0_dp
                        do r = 1, nrys
                            val = val + work%Ix(r, ex, fx) * work%Iy(r, ey, fy) * work%Iz(r, ez, fz)
                        end do
                        work%e0f0(idx_e, idx_f) = work%e0f0(idx_e, idx_f) + val
                    end do
                end do

            else
                ! Short-range erfc = Full - LR
                call eri_rys_roots_weights(nrys, T, u_raw(1:nrys), w_raw(1:nrys))
                call build_1d_rys_tables(Lab, Lcd, nrys, u_raw(1:nrys), PA, QC, PQ, p, q, work%Ix, work%Iy, work%Iz)
                do fz = 0, Lcd
                    do ez = 0, Lab
                        do r = 1, nrys
                            work%Iz(r, ez, fz) = work%Iz(r, ez, fz) * (pre * w_raw(r))
                        end do
                    end do
                end do
                do idx_f = 1, nf_tot
                    fx = f_lx(idx_f); fy = f_ly(idx_f); fz = f_lz(idx_f)
                    do idx_e = 1, ne_tot
                        ex = e_lx(idx_e); ey = e_ly(idx_e); ez = e_lz(idx_e)
                        val = 0.0_dp
                        do r = 1, nrys
                            val = val + work%Ix(r, ex, fx) * work%Iy(r, ey, fy) * work%Iz(r, ez, fz)
                        end do
                        work%e0f0(idx_e, idx_f) = work%e0f0(idx_e, idx_f) + val
                    end do
                end do

                theta = (omega * omega) / (omega * omega + rho)
                sq_theta = sqrt(theta)
                call eri_rys_roots_weights(nrys, theta * T, u_raw(1:nrys), w_raw(1:nrys))
                u_eff(1:nrys) = theta * u_raw(1:nrys)
                w_eff(1:nrys) = (pre * sq_theta) * w_raw(1:nrys)
                call build_1d_rys_tables(Lab, Lcd, nrys, u_eff(1:nrys), PA, QC, PQ, p, q, work%Ix, work%Iy, work%Iz)
                do fz = 0, Lcd
                    do ez = 0, Lab
                        do r = 1, nrys
                            work%Iz(r, ez, fz) = work%Iz(r, ez, fz) * w_eff(r)
                        end do
                    end do
                end do
                do idx_f = 1, nf_tot
                    fx = f_lx(idx_f); fy = f_ly(idx_f); fz = f_lz(idx_f)
                    do idx_e = 1, ne_tot
                        ex = e_lx(idx_e); ey = e_ly(idx_e); ez = e_lz(idx_e)
                        val = 0.0_dp
                        do r = 1, nrys
                            val = val + work%Ix(r, ex, fx) * work%Iy(r, ey, fy) * work%Iz(r, ez, fz)
                        end do
                        work%e0f0(idx_e, idx_f) = work%e0f0(idx_e, idx_f) - val
                    end do
                end do
            end if
        end do
    end do

    ! Ket HRR: (e, 0 | f, 0) -> (e, 0 | c, d) stored in work%tmp1(1:ne_tot * ncd)
    call hrr_transfer(ne_tot, Lc, Ld, CD, work%e0f0, work%max_ne, work%hrr0, work%hrr1, work%tmp1, ne_tot)

    ! Transpose (ne_tot, ncd) -> cd_e(ncd, ne_tot)
    do idx_e = 1, ne_tot
        do ic = 1, ncd
            work%cd_e(ic, idx_e) = work%tmp1((ic - 1) * ne_tot + idx_e)
        end do
    end do

    ! Bra HRR: (cd | e, 0) -> cart_ab(ncd, nab)
    ! Note: hrr_transfer produces (ncd | ia + (ib-1)*na)
    call hrr_transfer(ncd, La, Lb, AB, work%cd_e, work%max_ncd, work%hrr0, work%hrr1, work%cart_ab, work%max_ncd)

    ! Transpose cart_ab(c + (d-1)*nc, a + (b-1)*na) -> out(a, b, c, d)
    do id = 1, nd
        do ic = 1, nc
            src = (id - 1) * nc + ic
            do ib = 1, nb
                do ia = 1, na
                    dst = ia + (ib - 1) * na + (ic - 1) * nab + (id - 1) * nab * nc
                    out(dst) = work%cart_ab(src, (ib - 1) * na + ia)
                end do
            end do
        end do
    end do
end subroutine eri_general_cart_L

!===============================================================================
! 6. Shell-Quartet Dispatcher & On-the-Fly Cartesian -> Spherical/Scaled Transform
!===============================================================================
subroutine eri_shell_quartet(env, ish, jsh, ksh, lsh, buf, work, omega_in, rs_mode_in)
    type(eri_env_t), intent(in) :: env
    integer, intent(in) :: ish, jsh, ksh, lsh
    real(dp), intent(out) :: buf(*)
    type(eri_work_t), intent(inout) :: work
    real(dp), intent(in), optional :: omega_in
    integer, intent(in), optional :: rs_mode_in

    integer :: ipair, jpair
    real(dp) :: omega
    integer :: rs_mode, na, nb, nc, nd, ntot

    omega = 0.0_dp
    if (present(omega_in)) omega = omega_in
    rs_mode = RS_FULL
    if (present(rs_mode_in)) rs_mode = rs_mode_in

    ipair = env%pair_idx(ish, jsh)
    jpair = env%pair_idx(ksh, lsh)
    if (ipair == 0 .or. jpair == 0) then
        na = env%shells(ish)%nbas
        nb = env%shells(jsh)%nbas
        nc = env%shells(ksh)%nbas
        nd = env%shells(lsh)%nbas
        ntot = na * nb * nc * nd
        buf(1:ntot) = 0.0_dp
        return
    end if

    call eri_shell_quartet_pair_ordered(env, ish, jsh, ksh, lsh, &
        env%pairs(ipair), env%pairs(jpair), buf, work, omega, rs_mode)
end subroutine eri_shell_quartet

! Computes quartet for (pab, pcd) using canonical orientation pab%ish >= pab%jsh, pcd%ish >= pcd%jsh
subroutine eri_shell_quartet_pair(env, pab, pcd, buf, work, omega, rs_mode)
    type(eri_env_t), intent(in) :: env
    type(eri_pair_t), intent(in) :: pab, pcd
    real(dp), intent(out) :: buf(*)
    type(eri_work_t), intent(inout) :: work
    real(dp), intent(in) :: omega
    integer, intent(in) :: rs_mode

    call eri_shell_quartet_pair_ordered(env, pab%ish, pab%jsh, pcd%ish, pcd%jsh, &
        pab, pcd, buf, work, omega, rs_mode)
end subroutine eri_shell_quartet_pair

subroutine eri_shell_quartet_pair_ordered(env, ish, jsh, ksh, lsh, pab, pcd, buf, work, omega, rs_mode)
    type(eri_env_t), intent(in) :: env
    integer, intent(in) :: ish, jsh, ksh, lsh
    type(eri_pair_t), intent(in) :: pab, pcd
    real(dp), intent(out) :: buf(*)
    type(eri_work_t), intent(inout) :: work
    real(dp), intent(in) :: omega
    integer, intent(in) :: rs_mode

    integer :: La, Lb, Lc, Ld, nca, ncb, ncc, ncd, nba, nbb, nbc, nbd
    logical :: swap_ab, swap_cd, need_tr

    La = env%shells(ish)%L; Lb = env%shells(jsh)%L
    Lc = env%shells(ksh)%L; Ld = env%shells(lsh)%L
    nca = env%shells(ish)%ncar; ncb = env%shells(jsh)%ncar
    ncc = env%shells(ksh)%ncar; ncd = env%shells(lsh)%ncar
    nba = env%shells(ish)%nbas; nbb = env%shells(jsh)%nbas
    nbc = env%shells(ksh)%nbas; nbd = env%shells(lsh)%nbas

    swap_ab = (ish /= pab%ish)
    swap_cd = (ksh /= pcd%ish)
    need_tr = env%shells(ish)%needs_trans .or. env%shells(jsh)%needs_trans .or. &
              env%shells(ksh)%needs_trans .or. env%shells(lsh)%needs_trans

    ! Choose destination for raw canonical Cartesian integrals
    if (need_tr) then
        call eval_cart_quartet(La, Lb, Lc, Ld, pab, pcd, swap_ab, swap_cd, work%raw_q, work, omega, rs_mode)
        call transform_quartet_4idx( &
            env%shells(ish), env%shells(jsh), env%shells(ksh), env%shells(lsh), &
            work%raw_q, buf, work)
    else
        call eval_cart_quartet(La, Lb, Lc, Ld, pab, pcd, swap_ab, swap_cd, buf, work, omega, rs_mode)
    end if
end subroutine eri_shell_quartet_pair_ordered

subroutine eval_cart_quartet(La, Lb, Lc, Ld, pab, pcd, swap_ab, swap_cd, out, work, omega, rs_mode)
    integer, intent(in) :: La, Lb, Lc, Ld
    type(eri_pair_t), intent(in) :: pab, pcd
    logical, intent(in) :: swap_ab, swap_cd
    real(dp), intent(out) :: out(*)
    type(eri_work_t), intent(inout) :: work
    real(dp), intent(in) :: omega
    integer, intent(in) :: rs_mode

    integer :: nca, ncb, ncc, ncd, ia, ib, ic, id, idx, idx_t
    real(dp) :: buf_sp(81)

    if (La <= 1 .and. Lb <= 1 .and. Lc <= 1 .and. Ld <= 1) then
        select case (La * 1000 + Lb * 100 + Lc * 10 + Ld)
        case (0000)
            call eri_ssss(pab, pcd, out, omega, rs_mode)
            return
        case (1000)
            call eri_psss(pab, pcd, swap_ab, out, omega, rs_mode)
            return
        case (0100)
            call eri_psss(pab, pcd, .not. swap_ab, out, omega, rs_mode)
            return
        case (0010)
            call eri_psss(pcd, pab, swap_cd, out, omega, rs_mode)
            return
        case (0001)
            call eri_psss(pcd, pab, .not. swap_cd, out, omega, rs_mode)
            return
        case (1100)
            call eri_ppss(pab, pcd, out, omega, rs_mode)
            if (swap_ab) call transpose_ab_33(out)
            return
        case (0011)
            call eri_ppss(pcd, pab, out, omega, rs_mode)
            if (swap_cd) call transpose_ab_33(out)
            return
        case (1010)
            call eri_psps(pab, pcd, swap_ab, swap_cd, out, omega, rs_mode)
            return
        case (0110)
            call eri_psps(pab, pcd, .not. swap_ab, swap_cd, out, omega, rs_mode)
            return
        case (1001)
            call eri_psps(pab, pcd, swap_ab, .not. swap_cd, out, omega, rs_mode)
            return
        case (0101)
            call eri_psps(pab, pcd, .not. swap_ab, .not. swap_cd, out, omega, rs_mode)
            return
        case (1110)
            call eri_ppps(pab, pcd, swap_cd, out, omega, rs_mode)
            if (swap_ab) call transpose_ab_33k(3, out)
            return
        case (1101)
            call eri_ppps(pab, pcd, .not. swap_cd, out, omega, rs_mode)
            if (swap_ab) call transpose_ab_33k(3, out)
            return
        case (1011)
            call eri_ppps(pcd, pab, swap_ab, buf_sp(1:27), omega, rs_mode)
            if (swap_cd) call transpose_ab_33k(3, buf_sp(1:27))
            ! buf_sp(c, d, a) -> out(a, c, d)
            do id = 1, 3
                do ic = 1, 3
                    do ia = 1, 3
                        out(ia + (ic - 1) * 3 + (id - 1) * 9) = buf_sp(ic + (id - 1) * 3 + (ia - 1) * 9)
                    end do
                end do
            end do
            return
        case (0111)
            call eri_ppps(pcd, pab, .not. swap_ab, buf_sp(1:27), omega, rs_mode)
            if (swap_cd) call transpose_ab_33k(3, buf_sp(1:27))
            ! buf_sp(c, d, b) -> out(b, c, d)
            do id = 1, 3
                do ic = 1, 3
                    do ib = 1, 3
                        out(ib + (ic - 1) * 3 + (id - 1) * 9) = buf_sp(ic + (id - 1) * 3 + (ib - 1) * 9)
                    end do
                end do
            end do
            return
        case (1111)
            call eri_pppp(pab, pcd, out, omega, rs_mode)
            if (swap_ab) call transpose_ab_33k(9, out)
            if (swap_cd) call transpose_cd_933(out)
            return
        end select
    end if

    ! General Rys + HRR path (ensure La >= Lb and Lc >= Ld inside Rys/HRR)
    nca = ncart_of_L(La); ncb = ncart_of_L(Lb)
    ncc = ncart_of_L(Lc); ncd = ncart_of_L(Ld)

    if (La >= Lb .and. Lc >= Ld) then
        call eri_general_cart_L(La, Lb, Lc, Ld, pab, pcd, swap_ab, swap_cd, out, work, omega, rs_mode)
    else if (La < Lb .and. Lc >= Ld) then
        call eri_general_cart_L(Lb, La, Lc, Ld, pab, pcd, .not. swap_ab, swap_cd, work%tr_q, work, omega, rs_mode)
        do id = 1, ncd
            do ic = 1, ncc
                do ib = 1, ncb
                    do ia = 1, nca
                        idx   = ia + (ib - 1) * nca + (ic - 1) * nca * ncb + (id - 1) * nca * ncb * ncc
                        idx_t = ib + (ia - 1) * ncb + (ic - 1) * nca * ncb + (id - 1) * nca * ncb * ncc
                        out(idx) = work%tr_q(idx_t)
                    end do
                end do
            end do
        end do
    else if (La >= Lb .and. Lc < Ld) then
        call eri_general_cart_L(La, Lb, Ld, Lc, pab, pcd, swap_ab, .not. swap_cd, work%tr_q, work, omega, rs_mode)
        do id = 1, ncd
            do ic = 1, ncc
                do ib = 1, ncb
                    do ia = 1, nca
                        idx   = ia + (ib - 1) * nca + (ic - 1) * nca * ncb + (id - 1) * nca * ncb * ncc
                        idx_t = ia + (ib - 1) * nca + (id - 1) * nca * ncb + (ic - 1) * nca * ncb * ncd
                        out(idx) = work%tr_q(idx_t)
                    end do
                end do
            end do
        end do
    else
        call eri_general_cart_L(Lb, La, Ld, Lc, pab, pcd, .not. swap_ab, .not. swap_cd, work%tr_q, work, omega, rs_mode)
        do id = 1, ncd
            do ic = 1, ncc
                do ib = 1, ncb
                    do ia = 1, nca
                        idx   = ia + (ib - 1) * nca + (ic - 1) * nca * ncb + (id - 1) * nca * ncb * ncc
                        idx_t = ib + (ia - 1) * ncb + (id - 1) * nca * ncb + (ic - 1) * nca * ncb * ncd
                        out(idx) = work%tr_q(idx_t)
                    end do
                end do
            end do
        end do
    end if
end subroutine eval_cart_quartet

subroutine transpose_ab_33(arr)
    real(dp), intent(inout) :: arr(3, 3)
    integer :: i, j
    real(dp) :: t
    do j = 1, 3
        do i = 1, j - 1
            t = arr(i, j); arr(i, j) = arr(j, i); arr(j, i) = t
        end do
    end do
end subroutine transpose_ab_33

subroutine transpose_ab_33k(k, arr)
    integer, intent(in) :: k
    real(dp), intent(inout) :: arr(3, 3, k)
    integer :: i, j, m
    real(dp) :: t
    do m = 1, k
        do j = 1, 3
            do i = 1, j - 1
                t = arr(i, j, m); arr(i, j, m) = arr(j, i, m); arr(j, i, m) = t
            end do
        end do
    end do
end subroutine transpose_ab_33k

subroutine transpose_cd_933(arr)
    real(dp), intent(inout) :: arr(9, 3, 3)
    integer :: i, j, m
    real(dp) :: t
    do j = 1, 3
        do i = 1, j - 1
            do m = 1, 9
                t = arr(m, i, j); arr(m, i, j) = arr(m, j, i); arr(m, j, i) = t
            end do
        end do
    end do
end subroutine transpose_cd_933

! Transform canonical Cartesian quartet (nca, ncb, ncc, ncd) -> (nba, nbb, nbc, nbd)
subroutine transform_quartet_4idx(sha, shb, shc, shd, raw, out, work)
    type(eri_shell_t), intent(in) :: sha, shb, shc, shd
    real(dp), intent(in) :: raw(*)
    real(dp), intent(out) :: out(*)
    type(eri_work_t), intent(inout) :: work

    integer :: nca, ncb, ncc, ncd, nba, nbb, nbc, nbd
    integer :: n1, n2, n3, n4

    nca = sha%ncar; ncb = shb%ncar; ncc = shc%ncar; ncd = shd%ncar
    nba = sha%nbas; nbb = shb%nbas; nbc = shc%nbas; nbd = shd%nbas

    ! Mode 1: (nca) x (ncb*ncc*ncd) -> (nba) x (ncb*ncc*ncd) in tmp1
    if (sha%needs_trans) then
        call dgemm('T', 'N', nba, ncb * ncc * ncd, nca, 1.0_dp, sha%Tmat, nca, raw, nca, 0.0_dp, work%tmp1, nba)
    else
        n1 = nca * ncb * ncc * ncd
        work%tmp1(1:n1) = raw(1:n1)
    end if

    ! Mode 2: (nba, ncb, ncc*ncd) -> (nba, nbb, ncc*ncd) in tmp2
    if (shb%needs_trans) then
        call transform_mode2(nba, ncb, ncc * ncd, nbb, shb%Tmat, work%tmp1, work%tmp2)
    else
        n2 = nba * ncb * ncc * ncd
        work%tmp2(1:n2) = work%tmp1(1:n2)
    end if

    ! Mode 3: (nba*nbb, ncc, ncd) -> (nba*nbb, nbc, ncd) in tmp3
    if (shc%needs_trans) then
        call transform_mode2(nba * nbb, ncc, ncd, nbc, shc%Tmat, work%tmp2, work%tmp3)
    else
        n3 = nba * nbb * ncc * ncd
        work%tmp3(1:n3) = work%tmp2(1:n3)
    end if

    ! Mode 4: (nba*nbb*nbc, ncd) -> (nba*nbb*nbc, nbd) in out
    if (shd%needs_trans) then
        call dgemm('N', 'N', nba * nbb * nbc, nbd, ncd, 1.0_dp, work%tmp3, nba * nbb * nbc, shd%Tmat, ncd, &
                   0.0_dp, out, nba * nbb * nbc)
    else
        n4 = nba * nbb * nbc * ncd
        out(1:n4) = work%tmp3(1:n4)
    end if
end subroutine transform_quartet_4idx

subroutine transform_mode2(n_left, n_mid_in, n_right, n_mid_out, Tmat, inp, out)
    integer, intent(in) :: n_left, n_mid_in, n_right, n_mid_out
    real(dp), intent(in) :: Tmat(n_mid_in, n_mid_out)
    real(dp), intent(in) :: inp(n_left, n_mid_in, n_right)
    real(dp), intent(out) :: out(n_left, n_mid_out, n_right)
    integer :: ir

    do ir = 1, n_right
        call dgemm('N', 'N', n_left, n_mid_out, n_mid_in, 1.0_dp, inp(1, 1, ir), n_left, &
                   Tmat, n_mid_in, 0.0_dp, out(1, 1, ir), n_left)
    end do
end subroutine transform_mode2

!===============================================================================
! 7. Direct J and K Matrix Builders (RHF, UHF, Fragment Masks, Range-Separated)
!===============================================================================
subroutine estimate_pair_work(env, q_cutoff, n_est, total_work)
    type(eri_env_t), intent(in) :: env
    real(dp), intent(in) :: q_cutoff
    integer(i8), intent(out) :: n_est(env%npair), total_work
    integer :: ipair, j_lim
    real(dp) :: qab, qmax_all

    total_work = 0_i8
    if (env%npair <= 0) return
    qmax_all = env%pairs(1)%Q_val
    j_lim = env%npair
    do ipair = 1, env%npair
        qab = env%pairs(ipair)%Q_val
        if (qab * qmax_all < q_cutoff) then
            n_est(ipair) = 0_i8
            cycle
        end if
        do while (j_lim > 0)
            if (qab * env%pairs(j_lim)%Q_val >= q_cutoff) exit
            j_lim = j_lim - 1
        end do
        n_est(ipair) = int(min(ipair, j_lim), i8)
        total_work = total_work + n_est(ipair)
    end do
end subroutine estimate_pair_work

subroutine update_pair_progress(add_work, total_work, done_work, last_pct)
    integer(i8), intent(in) :: add_work, total_work
    integer(i8), intent(inout) :: done_work
    integer, intent(inout) :: last_pct
    integer :: pct

    done_work = done_work + add_work
    if (total_work > 0_i8) then
        pct = int(min(100_i8, (done_work * 100_i8) / total_work))
        if (pct > last_pct) then
            last_pct = pct
            call showprog(last_pct, 100)
        end if
    end if
end subroutine update_pair_progress

subroutine compute_pair_Pmax(env, P, Pmax_pair, Pmax_global)
    type(eri_env_t), intent(in) :: env
    real(dp), intent(in) :: P(env%nbasis, env%nbasis)
    real(dp), intent(out) :: Pmax_pair(env%nshell, env%nshell), Pmax_global
    integer :: ish, jsh, i0, i1, j0, j1, mu, nu
    real(dp) :: v, mx

    Pmax_pair = 0.0_dp
    Pmax_global = 0.0_dp
    do ish = 1, env%nshell
        i0 = env%shells(ish)%bas_start
        i1 = env%shells(ish)%bas_end
        do jsh = 1, ish
            j0 = env%shells(jsh)%bas_start
            j1 = env%shells(jsh)%bas_end
            mx = 0.0_dp
            do nu = j0, j1
                do mu = i0, i1
                    v = max(abs(P(mu, nu)), abs(P(nu, mu)))
                    if (v > mx) mx = v
                end do
            end do
            Pmax_pair(ish, jsh) = mx
            Pmax_pair(jsh, ish) = mx
            if (mx > Pmax_global) Pmax_global = mx
        end do
    end do
end subroutine compute_pair_Pmax

subroutine eri_build_JK(env, P, J_mat, K_mat, do_J, do_K, thresh_in, omega_in, rs_mode_in, &
                        is_sym_in, atom_mask_bra, atom_mask_ket, show_prog_in)
    type(eri_env_t), intent(in) :: env
    real(dp), intent(in) :: P(env%nbasis, env%nbasis)
    real(dp), intent(out), optional :: J_mat(env%nbasis, env%nbasis), K_mat(env%nbasis, env%nbasis)
    logical, intent(in), optional :: do_J, do_K, is_sym_in, show_prog_in
    real(dp), intent(in), optional :: thresh_in, omega_in
    integer, intent(in), optional :: rs_mode_in
    logical, intent(in), optional :: atom_mask_bra(:), atom_mask_ket(:)

    logical :: want_J, want_K, is_sym, use_masks, ok_q, show_prog
    real(dp) :: thresh, omega, Pmax_glob, Qab, Qcd, Qmax_all, dmax, w_q, val, val2, q_cut
    integer :: rs_mode, ipair, jpair, ish, jsh, ksh, lsh
    integer :: i0, j0, k0, l0, nba, nbb, nbc, nbd, ia, ib, ic, id, idx
    integer :: mu, nu, la, si, nbas, last_pct, pct
    integer(i8) :: total_work, done_work
    integer(i8), allocatable :: n_est(:)
    real(dp), allocatable :: Pmax_sh(:,:), J_loc(:,:), K_loc(:,:), q_buf(:)
    type(eri_work_t) :: work_loc

    want_J = .true.; if (present(do_J)) want_J = do_J
    want_K = .true.; if (present(do_K)) want_K = do_K
    if (.not. present(J_mat)) want_J = .false.
    if (.not. present(K_mat)) want_K = .false.
    if (.not. (want_J .or. want_K)) return

    is_sym = .true.; if (present(is_sym_in)) is_sym = is_sym_in
    show_prog = .false.; if (present(show_prog_in)) show_prog = show_prog_in
    thresh = 1.0e-12_dp; if (present(thresh_in)) thresh = thresh_in
    omega  = 0.0_dp; if (present(omega_in)) omega = omega_in
    rs_mode = RS_FULL; if (present(rs_mode_in)) rs_mode = rs_mode_in
    use_masks = present(atom_mask_bra) .or. present(atom_mask_ket)

    nbas = env%nbasis
    if (want_J) J_mat = 0.0_dp
    if (want_K) K_mat = 0.0_dp
    if (.not. env%initialized .or. env%npair == 0) then
        if (show_prog) call showprog(100, 100)
        return
    end if

    allocate(Pmax_sh(env%nshell, env%nshell))
    call compute_pair_Pmax(env, P, Pmax_sh, Pmax_glob)
    if (Pmax_glob == 0.0_dp) then
        deallocate(Pmax_sh)
        if (show_prog) call showprog(100, 100)
        return
    end if
    Qmax_all = env%pairs(1)%Q_val

    if (show_prog) then
        allocate(n_est(env%npair))
        q_cut = (thresh * 0.1_dp) / (4.0_dp * Pmax_glob)
        call estimate_pair_work(env, q_cut, n_est, total_work)
        done_work = 0_i8
        last_pct = 0
        call showprog(0, 100)
    else
        allocate(n_est(1))
        n_est = 0_i8
        total_work = 0_i8
        done_work = 0_i8
        last_pct = 0
    end if

    !$OMP PARALLEL PRIVATE(ipair, jpair, ish, jsh, ksh, lsh, Qab, Qcd, dmax, ok_q, &
    !$OMP i0, j0, k0, l0, nba, nbb, nbc, nbd, w_q, ia, ib, ic, id, idx, mu, nu, la, si, &
    !$OMP val, val2, pct, J_loc, K_loc, q_buf, work_loc) &
    !$OMP SHARED(env, P, Pmax_sh, Pmax_glob, Qmax_all, thresh, omega, rs_mode, want_J, want_K, is_sym, &
    !$OMP use_masks, atom_mask_bra, atom_mask_ket, J_mat, K_mat, nbas, show_prog, n_est, total_work, &
    !$OMP done_work, last_pct) NUM_THREADS(nthreads)
    call eri_work_init(work_loc, env%max_L)
    allocate(q_buf((MAX_CART * MAX_CART)**2))
    if (want_J) then
        allocate(J_loc(nbas, nbas))
        J_loc = 0.0_dp
    end if
    if (want_K) then
        allocate(K_loc(nbas, nbas))
        K_loc = 0.0_dp
    end if

    !$OMP DO SCHEDULE(dynamic, 4)
    do ipair = 1, env%npair
        ish = env%pairs(ipair)%ish
        jsh = env%pairs(ipair)%jsh
        Qab = env%pairs(ipair)%Q_val
        if (Qab * Qmax_all * (4.0_dp * Pmax_glob) < thresh * 0.1_dp) cycle

        i0  = env%shells(ish)%bas_start
        j0  = env%shells(jsh)%bas_start
        nba = env%shells(ish)%nbas
        nbb = env%shells(jsh)%nbas

        do jpair = 1, ipair
            Qcd = env%pairs(jpair)%Q_val
            if (Qab * Qcd * (4.0_dp * Pmax_glob) < thresh * 0.1_dp) exit

            ksh = env%pairs(jpair)%ish
            lsh = env%pairs(jpair)%jsh

            dmax = 0.0_dp
            if (want_J) dmax = max(dmax, 4.0_dp * Pmax_sh(ish, jsh), 4.0_dp * Pmax_sh(ksh, lsh))
            if (want_K) dmax = max(dmax, Pmax_sh(ish, ksh), Pmax_sh(ish, lsh), &
                                         Pmax_sh(jsh, ksh), Pmax_sh(jsh, lsh))
            if (Qab * Qcd * dmax < thresh) cycle

            if (use_masks) then
                ok_q = .true.
                if (present(atom_mask_bra)) then
                    ok_q = ok_q .and. atom_mask_bra(env%shells(ish)%center) &
                                .and. atom_mask_bra(env%shells(jsh)%center)
                end if
                if (present(atom_mask_ket)) then
                    ok_q = ok_q .and. atom_mask_ket(env%shells(ksh)%center) &
                                .and. atom_mask_ket(env%shells(lsh)%center)
                end if
                if (.not. ok_q) cycle
            end if

            call eri_shell_quartet_pair(env, env%pairs(ipair), env%pairs(jpair), q_buf, work_loc, omega, rs_mode)

            k0  = env%shells(ksh)%bas_start
            l0  = env%shells(lsh)%bas_start
            nbc = env%shells(ksh)%nbas
            nbd = env%shells(lsh)%nbas

            w_q = 1.0_dp
            if (ish == jsh) w_q = w_q * 0.5_dp
            if (ksh == lsh) w_q = w_q * 0.5_dp
            if (ipair == jpair) w_q = w_q * 0.5_dp

            if (is_sym) then
                idx = 0
                do id = 1, nbd
                    si = l0 + id - 1
                    do ic = 1, nbc
                        la = k0 + ic - 1
                        do ib = 1, nbb
                            nu = j0 + ib - 1
                            do ia = 1, nba
                                idx = idx + 1
                                val = w_q * q_buf(idx)
                                if (abs(val) * dmax < thresh * 0.05_dp) cycle
                                mu = i0 + ia - 1

                                if (want_J) then
                                    val2 = 2.0_dp * val
                                    J_loc(mu, nu) = J_loc(mu, nu) + val2 * P(la, si)
                                    J_loc(la, si) = J_loc(la, si) + val2 * P(mu, nu)
                                end if
                                if (want_K) then
                                    K_loc(mu, la) = K_loc(mu, la) + val * P(nu, si)
                                    K_loc(nu, la) = K_loc(nu, la) + val * P(mu, si)
                                    K_loc(mu, si) = K_loc(mu, si) + val * P(nu, la)
                                    K_loc(nu, si) = K_loc(nu, si) + val * P(mu, la)
                                end if
                            end do
                        end do
                    end do
                end do
            else
                idx = 0
                do id = 1, nbd
                    si = l0 + id - 1
                    do ic = 1, nbc
                        la = k0 + ic - 1
                        do ib = 1, nbb
                            nu = j0 + ib - 1
                            do ia = 1, nba
                                idx = idx + 1
                                val = w_q * q_buf(idx)
                                if (abs(val) * dmax < thresh * 0.05_dp) cycle
                                mu = i0 + ia - 1

                                if (want_J) then
                                    J_loc(mu, nu) = J_loc(mu, nu) + val * (P(la, si) + P(si, la))
                                    J_loc(nu, mu) = J_loc(nu, mu) + val * (P(la, si) + P(si, la))
                                    J_loc(la, si) = J_loc(la, si) + val * (P(mu, nu) + P(nu, mu))
                                    J_loc(si, la) = J_loc(si, la) + val * (P(mu, nu) + P(nu, mu))
                                end if
                                if (want_K) then
                                    K_loc(mu, la) = K_loc(mu, la) + val * P(nu, si)
                                    K_loc(nu, la) = K_loc(nu, la) + val * P(mu, si)
                                    K_loc(mu, si) = K_loc(mu, si) + val * P(nu, la)
                                    K_loc(nu, si) = K_loc(nu, si) + val * P(mu, la)
                                    K_loc(la, mu) = K_loc(la, mu) + val * P(si, nu)
                                    K_loc(si, mu) = K_loc(si, mu) + val * P(la, nu)
                                    K_loc(la, nu) = K_loc(la, nu) + val * P(si, mu)
                                    K_loc(si, nu) = K_loc(si, nu) + val * P(la, mu)
                                end if
                            end do
                        end do
                    end do
                end do
            end if
        end do
        if (show_prog) then
            !$OMP CRITICAL (eri_prog_lock)
            call update_pair_progress(n_est(ipair), total_work, done_work, last_pct)
            !$OMP END CRITICAL (eri_prog_lock)
        end if
    end do
    !$OMP END DO

    !$OMP CRITICAL (eri_jk_accum)
    if (want_J) J_mat = J_mat + J_loc
    if (want_K) K_mat = K_mat + K_loc
    !$OMP END CRITICAL (eri_jk_accum)

    if (want_J) deallocate(J_loc)
    if (want_K) deallocate(K_loc)
    deallocate(q_buf)
    call eri_work_free(work_loc)
    !$OMP END PARALLEL

    if (show_prog .and. last_pct < 100) call showprog(100, 100)
    deallocate(n_est)

    if (is_sym) then
        if (want_J) J_mat = J_mat + transpose(J_mat)
        if (want_K) K_mat = K_mat + transpose(K_mat)
    end if
    deallocate(Pmax_sh)
end subroutine eri_build_JK

!-------------------------------------------------------------------------------
! Batched direct exchange builder for nmat antisymmetric matrices (P^T = -P)
! Computes K_arr(mu,la,m) = sum_{nu,si} (mu nu|la si) P_arr(nu,si,m) in a single
! AO shell-quartet pass for all m = 1..nmat. Supports RS_FULL, RS_LR, and RS_SR.
! Uses cache-contiguous (nmat, nbas, nbas) layout and optional showprog progress.
!-------------------------------------------------------------------------------
subroutine eri_build_K_batch(env, nmat, P_arr, K_arr, thresh_in, omega_in, rs_mode_in, show_prog_in)
    type(eri_env_t), intent(in) :: env
    integer, intent(in) :: nmat
    real(dp), intent(in) :: P_arr(env%nbasis, env%nbasis, nmat)
    real(dp), intent(out) :: K_arr(env%nbasis, env%nbasis, nmat)
    real(dp), intent(in), optional :: thresh_in, omega_in
    integer, intent(in), optional :: rs_mode_in
    logical, intent(in), optional :: show_prog_in

    logical :: show_prog
    real(dp) :: thresh, omega, Pmax_glob, Qab, Qcd, Qmax_all, dmax, w_q, val, pval, q_cut
    integer :: rs_mode, ipair, jpair, ish, jsh, ksh, lsh, m
    integer :: i0, j0, k0, l0, nba, nbb, nbc, nbd, ia, ib, ic, id, idx
    integer :: mu, nu, la, si, nbas, last_pct
    integer(i8) :: total_work, done_work
    integer(i8), allocatable :: n_est(:)
    real(dp), allocatable :: Pmax_sh(:,:), P_blk(:,:,:), K_blk(:,:,:), K_loc(:,:,:), q_buf(:)
    type(eri_work_t) :: work_loc

    thresh    = 1.0e-12_dp; if (present(thresh_in)) thresh = thresh_in
    omega     = 0.0_dp;     if (present(omega_in)) omega = omega_in
    rs_mode   = RS_FULL;    if (present(rs_mode_in)) rs_mode = rs_mode_in
    show_prog = .false.;    if (present(show_prog_in)) show_prog = show_prog_in

    nbas = env%nbasis
    K_arr = 0.0_dp
    if (.not. env%initialized .or. env%npair == 0 .or. nmat <= 0) then
        if (show_prog) call showprog(100, 100)
        return
    end if

    allocate(Pmax_sh(env%nshell, env%nshell), P_blk(nmat, nbas, nbas), K_blk(nmat, nbas, nbas))
    K_blk = 0.0_dp
    do nu = 1, nbas
        do mu = 1, nbas
            do m = 1, nmat
                P_blk(m, mu, nu) = P_arr(mu, nu, m)
            end do
        end do
    end do

    Pmax_sh = 0.0_dp
    Pmax_glob = 0.0_dp
    do ish = 1, env%nshell
        i0 = env%shells(ish)%bas_start; nba = env%shells(ish)%nbas
        do jsh = 1, env%nshell
            j0 = env%shells(jsh)%bas_start; nbb = env%shells(jsh)%nbas
            pval = maxval(abs(P_blk(1:nmat, i0:i0+nba-1, j0:j0+nbb-1)))
            Pmax_sh(ish, jsh) = pval
            if (pval > Pmax_glob) Pmax_glob = pval
        end do
    end do
    if (Pmax_glob == 0.0_dp) then
        deallocate(Pmax_sh, P_blk, K_blk)
        if (show_prog) call showprog(100, 100)
        return
    end if
    Qmax_all = env%pairs(1)%Q_val

    if (show_prog) then
        allocate(n_est(env%npair))
        q_cut = (thresh * 0.1_dp) / Pmax_glob
        call estimate_pair_work(env, q_cut, n_est, total_work)
        done_work = 0_i8
        last_pct = 0
        call showprog(0, 100)
    else
        allocate(n_est(1))
        n_est = 0_i8
        total_work = 0_i8
        done_work = 0_i8
        last_pct = 0
    end if

    !$OMP PARALLEL PRIVATE(ipair, jpair, ish, jsh, ksh, lsh, Qab, Qcd, dmax, &
    !$OMP i0, j0, k0, l0, nba, nbb, nbc, nbd, w_q, ia, ib, ic, id, idx, mu, nu, la, si, &
    !$OMP m, val, K_loc, q_buf, work_loc) &
    !$OMP SHARED(env, nmat, P_blk, K_blk, Pmax_sh, Pmax_glob, Qmax_all, thresh, omega, rs_mode, nbas, &
    !$OMP show_prog, n_est, total_work, done_work, last_pct) NUM_THREADS(nthreads)
    call eri_work_init(work_loc, env%max_L)
    allocate(q_buf((MAX_CART * MAX_CART)**2))
    allocate(K_loc(nmat, nbas, nbas))
    K_loc = 0.0_dp

    !$OMP DO SCHEDULE(dynamic, 4)
    do ipair = 1, env%npair
        ish = env%pairs(ipair)%ish
        jsh = env%pairs(ipair)%jsh
        Qab = env%pairs(ipair)%Q_val
        if (Qab * Qmax_all * Pmax_glob < thresh * 0.1_dp) then
            if (show_prog) then
                !$OMP CRITICAL (eri_kbatch_prog)
                call update_pair_progress(n_est(ipair), total_work, done_work, last_pct)
                !$OMP END CRITICAL (eri_kbatch_prog)
            end if
            cycle
        end if

        i0  = env%shells(ish)%bas_start
        j0  = env%shells(jsh)%bas_start
        nba = env%shells(ish)%nbas
        nbb = env%shells(jsh)%nbas

        do jpair = 1, ipair
            Qcd = env%pairs(jpair)%Q_val
            if (Qab * Qcd * Pmax_glob < thresh * 0.1_dp) exit

            ksh = env%pairs(jpair)%ish
            lsh = env%pairs(jpair)%jsh
            dmax = max(Pmax_sh(ish, ksh), Pmax_sh(ish, lsh), Pmax_sh(jsh, ksh), Pmax_sh(jsh, lsh))
            if (Qab * Qcd * dmax < thresh) cycle

            call eri_shell_quartet_pair(env, env%pairs(ipair), env%pairs(jpair), q_buf, work_loc, omega, rs_mode)

            k0  = env%shells(ksh)%bas_start
            l0  = env%shells(lsh)%bas_start
            nbc = env%shells(ksh)%nbas
            nbd = env%shells(lsh)%nbas

            w_q = 1.0_dp
            if (ish == jsh) w_q = w_q * 0.5_dp
            if (ksh == lsh) w_q = w_q * 0.5_dp
            if (ipair == jpair) w_q = w_q * 0.5_dp

            idx = 0
            do id = 1, nbd
                si = l0 + id - 1
                do ic = 1, nbc
                    la = k0 + ic - 1
                    do ib = 1, nbb
                        nu = j0 + ib - 1
                        do ia = 1, nba
                            idx = idx + 1
                            val = w_q * q_buf(idx)
                            if (abs(val) * dmax < thresh * 0.05_dp) cycle
                            mu = i0 + ia - 1
                            do m = 1, nmat
                                K_loc(m, mu, la) = K_loc(m, mu, la) + val * P_blk(m, nu, si)
                                K_loc(m, nu, la) = K_loc(m, nu, la) + val * P_blk(m, mu, si)
                                K_loc(m, mu, si) = K_loc(m, mu, si) + val * P_blk(m, nu, la)
                                K_loc(m, nu, si) = K_loc(m, nu, si) + val * P_blk(m, mu, la)
                            end do
                        end do
                    end do
                end do
            end do
        end do

        if (show_prog) then
            !$OMP CRITICAL (eri_kbatch_prog)
            call update_pair_progress(n_est(ipair), total_work, done_work, last_pct)
            !$OMP END CRITICAL (eri_kbatch_prog)
        end if
    end do
    !$OMP END DO

    !$OMP CRITICAL (eri_kbatch_accum)
    K_blk = K_blk + K_loc
    !$OMP END CRITICAL (eri_kbatch_accum)

    deallocate(K_loc, q_buf)
    call eri_work_free(work_loc)
    !$OMP END PARALLEL

    if (show_prog .and. last_pct < 100) call showprog(100, 100)
    do la = 1, nbas
        do mu = 1, nbas
            do m = 1, nmat
                K_arr(mu, la, m) = K_blk(m, mu, la) - K_blk(m, la, mu)
            end do
        end do
    end do
    deallocate(Pmax_sh, P_blk, K_blk, n_est)
end subroutine eri_build_K_batch

subroutine eri_build_JK_uhf(env, Ptot_in, Pa_in, Pb_in, J_mat, Ka_mat, Kb_mat, thresh_in, omega_in, rs_mode_in, show_prog_in)
    type(eri_env_t), intent(in) :: env
    real(dp), intent(in) :: Ptot_in(env%nbasis, env%nbasis), Pa_in(env%nbasis, env%nbasis), Pb_in(env%nbasis, env%nbasis)
    real(dp), intent(out) :: J_mat(env%nbasis, env%nbasis), Ka_mat(env%nbasis, env%nbasis), Kb_mat(env%nbasis, env%nbasis)
    real(dp), intent(in), optional :: thresh_in, omega_in
    integer, intent(in), optional :: rs_mode_in
    logical, intent(in), optional :: show_prog_in

    logical :: show_prog
    real(dp) :: thresh, omega, Pt_glob, Pa_glob, Pb_glob, Pmax_glob, Qab, Qcd, Qmax_all, dmax, w_q, val, val2, q_cut
    integer :: rs_mode, ipair, jpair, ish, jsh, ksh, lsh
    integer :: i0, j0, k0, l0, nba, nbb, nbc, nbd, ia, ib, ic, id, idx
    integer :: mu, nu, la, si, nbas, last_pct
    integer(i8) :: total_work, done_work
    integer(i8), allocatable :: n_est(:)
    real(dp), allocatable :: Pt_sh(:,:), Pa_sh(:,:), Pb_sh(:,:)
    real(dp), allocatable :: J_loc(:,:), Ka_loc(:,:), Kb_loc(:,:), q_buf(:)
    type(eri_work_t) :: work_loc

    show_prog = .false.; if (present(show_prog_in)) show_prog = show_prog_in
    thresh = 1.0e-12_dp; if (present(thresh_in)) thresh = thresh_in
    omega  = 0.0_dp; if (present(omega_in)) omega = omega_in
    rs_mode = RS_FULL; if (present(rs_mode_in)) rs_mode = rs_mode_in

    nbas = env%nbasis
    J_mat  = 0.0_dp
    Ka_mat = 0.0_dp
    Kb_mat = 0.0_dp
    if (.not. env%initialized .or. env%npair == 0) then
        if (show_prog) call showprog(100, 100)
        return
    end if

    allocate(Pt_sh(env%nshell, env%nshell), Pa_sh(env%nshell, env%nshell), Pb_sh(env%nshell, env%nshell))
    call compute_pair_Pmax(env, Ptot_in, Pt_sh, Pt_glob)
    call compute_pair_Pmax(env, Pa_in,   Pa_sh, Pa_glob)
    call compute_pair_Pmax(env, Pb_in,   Pb_sh, Pb_glob)
    Pmax_glob = max(4.0_dp * Pt_glob, Pa_glob, Pb_glob)
    if (Pmax_glob == 0.0_dp) then
        deallocate(Pt_sh, Pa_sh, Pb_sh)
        if (show_prog) call showprog(100, 100)
        return
    end if
    Qmax_all = env%pairs(1)%Q_val

    if (show_prog) then
        allocate(n_est(env%npair))
        q_cut = (thresh * 0.1_dp) / Pmax_glob
        call estimate_pair_work(env, q_cut, n_est, total_work)
        done_work = 0_i8
        last_pct = 0
        call showprog(0, 100)
    else
        allocate(n_est(1))
        n_est = 0_i8
        total_work = 0_i8
        done_work = 0_i8
        last_pct = 0
    end if

    !$OMP PARALLEL PRIVATE(ipair, jpair, ish, jsh, ksh, lsh, Qab, Qcd, dmax, &
    !$OMP i0, j0, k0, l0, nba, nbb, nbc, nbd, w_q, ia, ib, ic, id, idx, mu, nu, la, si, &
    !$OMP val, val2, J_loc, Ka_loc, Kb_loc, q_buf, work_loc) &
    !$OMP SHARED(env, Ptot_in, Pa_in, Pb_in, Pt_sh, Pa_sh, Pb_sh, Pmax_glob, Qmax_all, thresh, omega, &
    !$OMP rs_mode, J_mat, Ka_mat, Kb_mat, nbas, show_prog, n_est, total_work, done_work, last_pct) NUM_THREADS(nthreads)
    call eri_work_init(work_loc, env%max_L)
    allocate(q_buf((MAX_CART * MAX_CART)**2))
    allocate(J_loc(nbas, nbas), Ka_loc(nbas, nbas), Kb_loc(nbas, nbas))
    J_loc = 0.0_dp; Ka_loc = 0.0_dp; Kb_loc = 0.0_dp

    !$OMP DO SCHEDULE(dynamic, 4)
    do ipair = 1, env%npair
        ish = env%pairs(ipair)%ish
        jsh = env%pairs(ipair)%jsh
        Qab = env%pairs(ipair)%Q_val
        if (Qab * Qmax_all * Pmax_glob < thresh * 0.1_dp) cycle

        i0  = env%shells(ish)%bas_start
        j0  = env%shells(jsh)%bas_start
        nba = env%shells(ish)%nbas
        nbb = env%shells(jsh)%nbas

        do jpair = 1, ipair
            Qcd = env%pairs(jpair)%Q_val
            if (Qab * Qcd * Pmax_glob < thresh * 0.1_dp) exit

            ksh = env%pairs(jpair)%ish
            lsh = env%pairs(jpair)%jsh

            dmax = max(4.0_dp * Pt_sh(ish, jsh), 4.0_dp * Pt_sh(ksh, lsh), &
                       Pa_sh(ish, ksh), Pa_sh(ish, lsh), Pa_sh(jsh, ksh), Pa_sh(jsh, lsh), &
                       Pb_sh(ish, ksh), Pb_sh(ish, lsh), Pb_sh(jsh, ksh), Pb_sh(jsh, lsh))
            if (Qab * Qcd * dmax < thresh) cycle

            call eri_shell_quartet_pair(env, env%pairs(ipair), env%pairs(jpair), q_buf, work_loc, omega, rs_mode)

            k0  = env%shells(ksh)%bas_start
            l0  = env%shells(lsh)%bas_start
            nbc = env%shells(ksh)%nbas
            nbd = env%shells(lsh)%nbas

            w_q = 1.0_dp
            if (ish == jsh) w_q = w_q * 0.5_dp
            if (ksh == lsh) w_q = w_q * 0.5_dp
            if (ipair == jpair) w_q = w_q * 0.5_dp

            idx = 0
            do id = 1, nbd
                si = l0 + id - 1
                do ic = 1, nbc
                    la = k0 + ic - 1
                    do ib = 1, nbb
                        nu = j0 + ib - 1
                        do ia = 1, nba
                            idx = idx + 1
                            val = w_q * q_buf(idx)
                            if (abs(val) * dmax < thresh * 0.05_dp) cycle
                            mu = i0 + ia - 1
                            val2 = 2.0_dp * val

                            J_loc(mu, nu)  = J_loc(mu, nu)  + val2 * Ptot_in(la, si)
                            J_loc(la, si)  = J_loc(la, si)  + val2 * Ptot_in(mu, nu)

                            Ka_loc(mu, la) = Ka_loc(mu, la) + val * Pa_in(nu, si)
                            Ka_loc(nu, la) = Ka_loc(nu, la) + val * Pa_in(mu, si)
                            Ka_loc(mu, si) = Ka_loc(mu, si) + val * Pa_in(nu, la)
                            Ka_loc(nu, si) = Ka_loc(nu, si) + val * Pa_in(mu, la)

                            Kb_loc(mu, la) = Kb_loc(mu, la) + val * Pb_in(nu, si)
                            Kb_loc(nu, la) = Kb_loc(nu, la) + val * Pb_in(mu, si)
                            Kb_loc(mu, si) = Kb_loc(mu, si) + val * Pb_in(nu, la)
                            Kb_loc(nu, si) = Kb_loc(nu, si) + val * Pb_in(mu, la)
                        end do
                    end do
                end do
            end do
        end do
        if (show_prog) then
            !$OMP CRITICAL (eri_prog_lock)
            call update_pair_progress(n_est(ipair), total_work, done_work, last_pct)
            !$OMP END CRITICAL (eri_prog_lock)
        end if
    end do
    !$OMP END DO

    !$OMP CRITICAL (eri_jkuhf_accum)
    J_mat  = J_mat  + J_loc
    Ka_mat = Ka_mat + Ka_loc
    Kb_mat = Kb_mat + Kb_loc
    !$OMP END CRITICAL (eri_jkuhf_accum)

    deallocate(J_loc, Ka_loc, Kb_loc, q_buf)
    call eri_work_free(work_loc)
    !$OMP END PARALLEL

    if (show_prog .and. last_pct < 100) call showprog(100, 100)
    deallocate(n_est)

    J_mat  = J_mat  + transpose(J_mat)
    Ka_mat = Ka_mat + transpose(Ka_mat)
    Kb_mat = Kb_mat + transpose(Kb_mat)
    deallocate(Pt_sh, Pa_sh, Pb_sh)
end subroutine eri_build_JK_uhf

!===============================================================================
! 8. Optional In-Core Packed ERI Array & MO-Basis Helpers
!===============================================================================
pure function pair_index_sym(i, j) result(ij)
    integer, intent(in) :: i, j
    integer(i8) :: ij
    integer(i8) :: a1, b1
    if (i >= j) then
        a1 = int(i, i8); b1 = int(j, i8)
    else
        a1 = int(j, i8); b1 = int(i, i8)
    end if
    ij = a1 * (a1 - 1_i8) / 2_i8 + b1
end function pair_index_sym

subroutine eri_build_incore(env, eri_packed, thresh_in, omega_in, rs_mode_in, show_prog_in)
    type(eri_env_t), intent(in) :: env
    real(dp), allocatable, intent(out) :: eri_packed(:)
    real(dp), intent(in), optional :: thresh_in, omega_in
    integer, intent(in), optional :: rs_mode_in
    logical, intent(in), optional :: show_prog_in

    logical :: show_prog
    integer(i8) :: npair_ao, nquart, idx4, p1, p2, total_work, done_work
    integer(i8), allocatable :: n_est(:)
    real(dp) :: thresh, omega
    integer :: rs_mode, ipair, jpair, ish, jsh, ksh, lsh
    integer :: i0, j0, k0, l0, nba, nbb, nbc, nbd, ia, ib, ic, id, idx
    integer :: mu, nu, la, si, last_pct
    real(dp), allocatable :: q_buf(:)
    type(eri_work_t) :: work_loc

    show_prog = .false.; if (present(show_prog_in)) show_prog = show_prog_in
    thresh = 1.0e-12_dp; if (present(thresh_in)) thresh = thresh_in
    omega  = 0.0_dp; if (present(omega_in)) omega = omega_in
    rs_mode = RS_FULL; if (present(rs_mode_in)) rs_mode = rs_mode_in

    npair_ao = int(env%nbasis, i8) * int(env%nbasis + 1, i8) / 2_i8
    nquart   = npair_ao * (npair_ao + 1_i8) / 2_i8
    allocate(eri_packed(nquart))
    eri_packed = 0.0_dp
    if (.not. env%initialized .or. env%npair == 0) then
        if (show_prog) call showprog(100, 100)
        return
    end if

    if (show_prog) then
        allocate(n_est(env%npair))
        call estimate_pair_work(env, thresh, n_est, total_work)
        done_work = 0_i8
        last_pct = 0
        call showprog(0, 100)
    else
        allocate(n_est(1))
        n_est = 0_i8
        total_work = 0_i8
        done_work = 0_i8
        last_pct = 0
    end if

    !$OMP PARALLEL PRIVATE(ipair, jpair, ish, jsh, ksh, lsh, i0, j0, k0, l0, &
    !$OMP nba, nbb, nbc, nbd, ia, ib, ic, id, idx, mu, nu, la, si, p1, p2, idx4, q_buf, work_loc) &
    !$OMP SHARED(env, eri_packed, thresh, omega, rs_mode, show_prog, n_est, total_work, done_work, last_pct) &
    !$OMP NUM_THREADS(nthreads)
    call eri_work_init(work_loc, env%max_L)
    allocate(q_buf((MAX_CART * MAX_CART)**2))
    !$OMP DO SCHEDULE(dynamic, 4)
    do ipair = 1, env%npair
        ish = env%pairs(ipair)%ish
        jsh = env%pairs(ipair)%jsh
        i0  = env%shells(ish)%bas_start
        j0  = env%shells(jsh)%bas_start
        nba = env%shells(ish)%nbas
        nbb = env%shells(jsh)%nbas

        do jpair = 1, ipair
            if (env%pairs(ipair)%Q_val * env%pairs(jpair)%Q_val < thresh) exit
            ksh = env%pairs(jpair)%ish
            lsh = env%pairs(jpair)%jsh
            k0  = env%shells(ksh)%bas_start
            l0  = env%shells(lsh)%bas_start
            nbc = env%shells(ksh)%nbas
            nbd = env%shells(lsh)%nbas

            call eri_shell_quartet_pair(env, env%pairs(ipair), env%pairs(jpair), q_buf, work_loc, omega, rs_mode)

            idx = 0
            do id = 1, nbd
                si = l0 + id - 1
                do ic = 1, nbc
                    la = k0 + ic - 1
                    if (ksh == lsh .and. la < si) then
                        idx = idx + nba * nbb
                        cycle
                    end if
                    p2 = pair_index_sym(la, si)
                    do ib = 1, nbb
                        nu = j0 + ib - 1
                        do ia = 1, nba
                            idx = idx + 1
                            mu = i0 + ia - 1
                            if (ish == jsh .and. mu < nu) cycle
                            p1 = pair_index_sym(mu, nu)
                            if (p1 >= p2) then
                                idx4 = p1 * (p1 - 1_i8) / 2_i8 + p2
                            else
                                idx4 = p2 * (p2 - 1_i8) / 2_i8 + p1
                            end if
                            eri_packed(idx4) = q_buf(idx)
                        end do
                    end do
                end do
            end do
        end do
        if (show_prog) then
            !$OMP CRITICAL (eri_prog_lock)
            call update_pair_progress(n_est(ipair), total_work, done_work, last_pct)
            !$OMP END CRITICAL (eri_prog_lock)
        end if
    end do
    !$OMP END DO
    deallocate(q_buf)
    call eri_work_free(work_loc)
    !$OMP END PARALLEL
    if (show_prog .and. last_pct < 100) call showprog(100, 100)
    deallocate(n_est)
end subroutine eri_build_incore

subroutine eri_calc_mo_quartet(env, Ci, Cj, Ck, Cl, val, thresh_in, omega_in, rs_mode_in)
    type(eri_env_t), intent(in) :: env
    real(dp), intent(in) :: Ci(env%nbasis), Cj(env%nbasis), Ck(env%nbasis), Cl(env%nbasis)
    real(dp), intent(out) :: val
    real(dp), intent(in), optional :: thresh_in, omega_in
    integer, intent(in), optional :: rs_mode_in

    real(dp), allocatable :: Pij(:,:), Pkl(:,:), Jmat(:,:)
    real(dp) :: thresh, omega
    integer :: rs_mode

    thresh = 1.0e-12_dp; if (present(thresh_in)) thresh = thresh_in
    omega  = 0.0_dp; if (present(omega_in)) omega = omega_in
    rs_mode = RS_FULL; if (present(rs_mode_in)) rs_mode = rs_mode_in

    allocate(Pij(env%nbasis, env%nbasis), Pkl(env%nbasis, env%nbasis), Jmat(env%nbasis, env%nbasis))
    call dger_outer(env%nbasis, Ci, Cj, Pij)
    call dger_outer(env%nbasis, Ck, Cl, Pkl)
    call eri_build_JK(env, Pkl, J_mat=Jmat, do_J=.true., do_K=.false., thresh_in=thresh, &
                      omega_in=omega, rs_mode_in=rs_mode, is_sym_in=.false.)
    val = sum(Pij * Jmat)
    deallocate(Pij, Pkl, Jmat)
contains
    subroutine dger_outer(n, x, y, A)
        integer, intent(in) :: n
        real(dp), intent(in) :: x(n), y(n)
        real(dp), intent(out) :: A(n, n)
        integer :: r, c
        do c = 1, n
            do r = 1, n
                A(r, c) = x(r) * y(c)
            end do
        end do
    end subroutine dger_outer
end subroutine eri_calc_mo_quartet

! Direct AO-driven calculation of J_mo(i,j) = (ii|jj) and K_mo(i,j) = (ij|ij)
subroutine eri_calc_mo_JK_pairs(env, C, norb, Jmo, Kmo, thresh_in, omega_in, rs_mode_in, show_prog_in)
    type(eri_env_t), intent(in) :: env
    integer, intent(in) :: norb
    real(dp), intent(in) :: C(env%nbasis, norb)
    real(dp), intent(out) :: Jmo(norb, norb), Kmo(norb, norb)
    real(dp), intent(in), optional :: thresh_in, omega_in
    integer, intent(in), optional :: rs_mode_in
    logical, intent(in), optional :: show_prog_in

    logical :: show_prog
    real(dp) :: thresh, omega, Cmax_glob, Qab, Qcd, Qmax_all, dmax, w_q, val, v_ab, v_cd, q_cut
    integer :: rs_mode, ipair, jpair, ish, jsh, ksh, lsh
    integer :: i0, j0, k0, l0, nba, nbb, nbc, nbd, ia, ib, ic, id, idx
    integer :: mu, nu, la, si, iorb, jorb, nbas, last_pct
    integer(i8) :: total_work, done_work
    integer(i8), allocatable :: n_est(:)
    real(dp), allocatable :: Cmax_sh(:), J_loc(:,:), K_loc(:,:), q_buf(:)
    real(dp), allocatable :: A_ab(:), B_cd(:)
    type(eri_work_t) :: work_loc

    show_prog = .false.; if (present(show_prog_in)) show_prog = show_prog_in
    thresh = 1.0e-12_dp; if (present(thresh_in)) thresh = thresh_in
    omega  = 0.0_dp; if (present(omega_in)) omega = omega_in
    rs_mode = RS_FULL; if (present(rs_mode_in)) rs_mode = rs_mode_in

    nbas = env%nbasis
    Jmo = 0.0_dp
    Kmo = 0.0_dp
    if (.not. env%initialized .or. env%npair == 0 .or. norb <= 0) then
        if (show_prog) call showprog(100, 100)
        return
    end if

    allocate(Cmax_sh(env%nshell))
    Cmax_glob = 0.0_dp
    do ish = 1, env%nshell
        Cmax_sh(ish) = maxval(abs(C(env%shells(ish)%bas_start:env%shells(ish)%bas_end, 1:norb)))
        if (Cmax_sh(ish) > Cmax_glob) Cmax_glob = Cmax_sh(ish)
    end do
    if (Cmax_glob == 0.0_dp) then
        deallocate(Cmax_sh)
        if (show_prog) call showprog(100, 100)
        return
    end if
    Qmax_all = env%pairs(1)%Q_val

    if (show_prog) then
        allocate(n_est(env%npair))
        q_cut = (thresh * 0.05_dp) / (Cmax_glob**4)
        call estimate_pair_work(env, q_cut, n_est, total_work)
        done_work = 0_i8
        last_pct = 0
        call showprog(0, 100)
    else
        allocate(n_est(1))
        n_est = 0_i8
        total_work = 0_i8
        done_work = 0_i8
        last_pct = 0
    end if

    !$OMP PARALLEL PRIVATE(ipair, jpair, ish, jsh, ksh, lsh, Qab, Qcd, dmax, &
    !$OMP i0, j0, k0, l0, nba, nbb, nbc, nbd, w_q, ia, ib, ic, id, idx, mu, nu, la, si, &
    !$OMP iorb, jorb, val, v_ab, v_cd, J_loc, K_loc, q_buf, A_ab, B_cd, work_loc) &
    !$OMP SHARED(env, C, norb, Cmax_sh, Cmax_glob, Qmax_all, thresh, omega, rs_mode, Jmo, Kmo, &
    !$OMP show_prog, n_est, total_work, done_work, last_pct) NUM_THREADS(nthreads)
    call eri_work_init(work_loc, env%max_L)
    allocate(q_buf((MAX_CART * MAX_CART)**2))
    allocate(J_loc(norb, norb), K_loc(norb, norb))
    allocate(A_ab(norb), B_cd(norb))
    J_loc = 0.0_dp
    K_loc = 0.0_dp

    !$OMP DO SCHEDULE(dynamic, 4)
    do ipair = 1, env%npair
        ish = env%pairs(ipair)%ish
        jsh = env%pairs(ipair)%jsh
        Qab = env%pairs(ipair)%Q_val
        if (Qab * Qmax_all * (Cmax_glob**4) < thresh * 0.05_dp) cycle

        i0  = env%shells(ish)%bas_start
        j0  = env%shells(jsh)%bas_start
        nba = env%shells(ish)%nbas
        nbb = env%shells(jsh)%nbas

        do jpair = 1, ipair
            Qcd = env%pairs(jpair)%Q_val
            if (Qab * Qcd * (Cmax_glob**4) < thresh * 0.05_dp) exit

            ksh = env%pairs(jpair)%ish
            lsh = env%pairs(jpair)%jsh
            dmax = Cmax_sh(ish) * Cmax_sh(jsh) * Cmax_sh(ksh) * Cmax_sh(lsh)
            if (Qab * Qcd * dmax < thresh * 0.1_dp) cycle

            call eri_shell_quartet_pair(env, env%pairs(ipair), env%pairs(jpair), q_buf, work_loc, omega, rs_mode)

            k0  = env%shells(ksh)%bas_start
            l0  = env%shells(lsh)%bas_start
            nbc = env%shells(ksh)%nbas
            nbd = env%shells(lsh)%nbas

            w_q = 1.0_dp
            if (ish == jsh) w_q = w_q * 0.5_dp
            if (ksh == lsh) w_q = w_q * 0.5_dp
            if (ipair == jpair) w_q = w_q * 0.5_dp

            ! Accumulate all 8-fold symmetry contributions directly into J_loc and K_loc
            ! Step 1: contract (a, b) into J and (a, c)/(b, c) into M_ac, M_ad?
            ! Direct loop over (a,b,c,d) with precomputed C products is compact & exact:
            idx = 0
            do id = 1, nbd
                si = l0 + id - 1
                do ic = 1, nbc
                    la = k0 + ic - 1
                    do iorb = 1, norb
                        B_cd(iorb) = C(la, iorb) * C(si, iorb)
                    end do
                    do ib = 1, nbb
                        nu = j0 + ib - 1
                        do ia = 1, nba
                            idx = idx + 1
                            val = w_q * q_buf(idx)
                            if (abs(val) * dmax < thresh * 0.05_dp) cycle
                            mu = i0 + ia - 1

                            ! J_loc(i, j) += 4 * val * C(mu,i) C(nu,i) C(la,j) C(si,j) (both (i,j) and (j,i))
                            do iorb = 1, norb
                                A_ab(iorb) = (4.0_dp * val) * C(mu, iorb) * C(nu, iorb)
                            end do
                            do jorb = 1, norb
                                v_cd = B_cd(jorb)
                                do iorb = 1, jorb
                                    J_loc(iorb, jorb) = J_loc(iorb, jorb) + A_ab(iorb) * v_cd
                                end do
                            end do
                            do iorb = 1, norb
                                v_ab = (4.0_dp * val) * C(mu, iorb) * C(nu, iorb)
                                do jorb = 1, iorb
                                    J_loc(jorb, iorb) = J_loc(jorb, iorb) + v_ab * B_cd(jorb)
                                end do
                            end do

                            ! K_loc(i, j) += 2 * val * [ C(mu,i)C(la,i) C(nu,j)C(si,j) + C(nu,i)C(la,i) C(mu,j)C(si,j)
                            !                          + C(mu,i)C(si,i) C(nu,j)C(la,j) + C(nu,i)C(si,i) C(mu,j)C(la,j) ]
                            do jorb = 1, norb
                                do iorb = 1, jorb
                                    K_loc(iorb, jorb) = K_loc(iorb, jorb) + (2.0_dp * val) * ( &
                                        (C(mu, iorb) * C(la, iorb)) * (C(nu, jorb) * C(si, jorb)) + &
                                        (C(nu, iorb) * C(la, iorb)) * (C(mu, jorb) * C(si, jorb)) + &
                                        (C(mu, iorb) * C(si, iorb)) * (C(nu, jorb) * C(la, jorb)) + &
                                        (C(nu, iorb) * C(si, iorb)) * (C(mu, jorb) * C(la, jorb)) )
                                end do
                            end do
                        end do
                    end do
                end do
            end do
        end do
        if (show_prog) then
            !$OMP CRITICAL (eri_prog_lock)
            call update_pair_progress(n_est(ipair), total_work, done_work, last_pct)
            !$OMP END CRITICAL (eri_prog_lock)
        end if
    end do
    !$OMP END DO

    !$OMP CRITICAL (eri_mojk_accum)
    Jmo = Jmo + J_loc
    Kmo = Kmo + K_loc
    !$OMP END CRITICAL (eri_mojk_accum)

    deallocate(J_loc, K_loc, q_buf, A_ab, B_cd)
    call eri_work_free(work_loc)
    !$OMP END PARALLEL

    if (show_prog .and. last_pct < 100) call showprog(100, 100)
    deallocate(n_est)

    do jorb = 1, norb
        do iorb = 1, jorb - 1
            Jmo(jorb, iorb) = Jmo(iorb, jorb)
            Kmo(jorb, iorb) = Kmo(iorb, jorb)
        end do
    end do
    deallocate(Cmax_sh)
end subroutine eri_calc_mo_JK_pairs

!===============================================================================
! 9. Exact 1-Electron Integrals (S, T, V_ne) Matching env's Basis Convention
!===============================================================================
subroutine os_overlap_1d(La, Lb, inv2p, PA, PB, S1d)
    integer, intent(in) :: La, Lb
    real(dp), intent(in) :: inv2p, PA, PB
    real(dp), intent(out) :: S1d(0:La, 0:Lb)
    integer :: i, j

    S1d(0, 0) = 1.0_dp
    if (La >= 1) then
        S1d(1, 0) = PA
        do i = 1, La - 1
            S1d(i + 1, 0) = PA * S1d(i, 0) + real(i, dp) * inv2p * S1d(i - 1, 0)
        end do
    end if
    if (Lb >= 1) then
        S1d(0, 1) = PB
        do j = 1, Lb - 1
            S1d(0, j + 1) = PB * S1d(0, j) + real(j, dp) * inv2p * S1d(0, j - 1)
        end do
        if (La >= 1) then
            do j = 1, Lb
                S1d(1, j) = PA * S1d(0, j) + real(j, dp) * inv2p * S1d(0, j - 1)
                do i = 2, La
                    S1d(i, j) = PA * S1d(i - 1, j) + real(i - 1, dp) * inv2p * S1d(i - 2, j) + &
                                real(j, dp) * inv2p * S1d(i - 1, j - 1)
                end do
            end do
        end if
    end if
end subroutine os_overlap_1d

subroutine eri_calc_1e_STV(env, S_mat, T_mat, V_mat)
    type(eri_env_t), intent(in) :: env
    real(dp), intent(out) :: S_mat(env%nbasis, env%nbasis)
    real(dp), intent(out) :: T_mat(env%nbasis, env%nbasis)
    real(dp), intent(out) :: V_mat(env%nbasis, env%nbasis)

    integer :: ipair, ish, jsh, La, Lb, Lab, nca, ncb, nba, nbb, nbas
    integer :: ip, jp, icen, nrys, r, le, ie, idx_e, ia, ib, mu, nu, i0, j0, nce
    integer :: ax, ay, az, bx, by, bz, ex, ey, ez
    integer :: e_lx(300), e_ly(300), e_lz(300)
    real(dp) :: p, inv2p, ea, eb, AB(3), AB2, mu_ab, Kab, Pxyz(3), PA(3), PB(3), PC(3)
    real(dp) :: pref_ovl, pref_nuc, T_c, Zc, u(MAX_RYS), w(MAX_RYS)
    real(dp) :: Sx(0:MAX_L+1, 0:MAX_L+1), Sy(0:MAX_L+1, 0:MAX_L+1), Sz(0:MAX_L+1, 0:MAX_L+1)
    real(dp) :: Tx, Ty, Tz, val, c00x, c00y, c00z, b10
    real(dp) :: Vx(MAX_RYS, 0:2*MAX_L), Vy(MAX_RYS, 0:2*MAX_L), Vz(MAX_RYS, 0:2*MAX_L)
    real(dp) :: S_car(MAX_CART, MAX_CART), T_car(MAX_CART, MAX_CART)
    real(dp) :: V_e0(300), V_car(MAX_CART, MAX_CART)
    real(dp) :: S_act(MAX_CART, MAX_CART), T_act(MAX_CART, MAX_CART), V_act(MAX_CART, MAX_CART)
    real(dp) :: tmp_m(MAX_CART, MAX_CART)
    real(dp) :: h0(1, 900), h1(1, 900)

    nbas = env%nbasis
    S_mat = 0.0_dp
    T_mat = 0.0_dp
    V_mat = 0.0_dp
    if (.not. env%initialized) return

    !$OMP PARALLEL PRIVATE(ipair, ish, jsh, La, Lb, Lab, nca, ncb, nba, nbb, &
    !$OMP ip, jp, icen, nrys, r, le, ie, idx_e, ia, ib, mu, nu, i0, j0, nce, &
    !$OMP ax, ay, az, bx, by, bz, ex, ey, ez, e_lx, e_ly, e_lz, &
    !$OMP p, inv2p, ea, eb, AB, AB2, mu_ab, Kab, Pxyz, PA, PB, PC, pref_ovl, pref_nuc, &
    !$OMP T_c, Zc, u, w, Sx, Sy, Sz, Tx, Ty, Tz, val, c00x, c00y, c00z, b10, &
    !$OMP Vx, Vy, Vz, S_car, T_car, V_e0, V_car, S_act, T_act, V_act, tmp_m, h0, h1) &
    !$OMP SHARED(env, S_mat, T_mat, V_mat, a, ncenter) NUM_THREADS(nthreads)
    !$OMP DO SCHEDULE(dynamic, 4)
    do ipair = 1, env%npair
        ish = env%pairs(ipair)%ish
        jsh = env%pairs(ipair)%jsh
        La  = env%shells(ish)%L
        Lb  = env%shells(jsh)%L
        Lab = La + Lb
        nca = env%shells(ish)%ncar
        ncb = env%shells(jsh)%ncar
        nba = env%shells(ish)%nbas
        nbb = env%shells(jsh)%nbas
        AB  = env%shells(ish)%coord - env%shells(jsh)%coord
        AB2 = dot_product(AB, AB)

        nce = 0
        do le = La, Lab
            do ie = 1, ncart_of_L(le)
                nce = nce + 1
                e_lx(nce) = cart_lx(ie, le)
                e_ly(nce) = cart_ly(ie, le)
                e_lz(nce) = cart_lz(ie, le)
            end do
        end do

        S_car(1:nca, 1:ncb) = 0.0_dp
        T_car(1:nca, 1:ncb) = 0.0_dp
        V_e0(1:nce)         = 0.0_dp

        nrys = Lab / 2 + 1

        do ip = 1, env%shells(ish)%nprim
            ea = env%shells(ish)%exps(ip)
            do jp = 1, env%shells(jsh)%nprim
                eb = env%shells(jsh)%exps(jp)
                p = ea + eb
                mu_ab = ea * eb / p
                if (mu_ab * AB2 > 60.0_dp) cycle
                Kab = exp(-mu_ab * AB2)
                val = env%shells(ish)%coeffs(ip) * env%shells(jsh)%coeffs(jp) * Kab
                if (abs(val) <= 1.0e-30_dp) cycle

                inv2p = 0.5_dp / p
                Pxyz = (ea * env%shells(ish)%coord + eb * env%shells(jsh)%coord) / p
                PA = Pxyz - env%shells(ish)%coord
                PB = Pxyz - env%shells(jsh)%coord

                ! 1D Overlap up to (La+1, Lb+1) for kinetic energy
                call os_overlap_1d(La + 1, Lb + 1, inv2p, PA(1), PB(1), Sx(0:La+1, 0:Lb+1))
                call os_overlap_1d(La + 1, Lb + 1, inv2p, PA(2), PB(2), Sy(0:La+1, 0:Lb+1))
                call os_overlap_1d(La + 1, Lb + 1, inv2p, PA(3), PB(3), Sz(0:La+1, 0:Lb+1))

                pref_ovl = val * (PI_DP / p)**1.5_dp
                do ib = 1, ncb
                    bx = cart_lx(ib, Lb); by = cart_ly(ib, Lb); bz = cart_lz(ib, Lb)
                    do ia = 1, nca
                        ax = cart_lx(ia, La); ay = cart_ly(ia, La); az = cart_lz(ia, La)
                        S_car(ia, ib) = S_car(ia, ib) + pref_ovl * Sx(ax, bx) * Sy(ay, by) * Sz(az, bz)

                        Tx = 4.0_dp * ea * eb * Sx(ax + 1, bx + 1)
                        if (bx > 0) Tx = Tx - 2.0_dp * ea * real(bx, dp) * Sx(ax + 1, bx - 1)
                        if (ax > 0) Tx = Tx - 2.0_dp * eb * real(ax, dp) * Sx(ax - 1, bx + 1)
                        if (ax > 0 .and. bx > 0) Tx = Tx + real(ax * bx, dp) * Sx(ax - 1, bx - 1)

                        Ty = 4.0_dp * ea * eb * Sy(ay + 1, by + 1)
                        if (by > 0) Ty = Ty - 2.0_dp * ea * real(by, dp) * Sy(ay + 1, by - 1)
                        if (ay > 0) Ty = Ty - 2.0_dp * eb * real(ay, dp) * Sy(ay - 1, by + 1)
                        if (ay > 0 .and. by > 0) Ty = Ty + real(ay * by, dp) * Sy(ay - 1, by - 1)

                        Tz = 4.0_dp * ea * eb * Sz(az + 1, bz + 1)
                        if (bz > 0) Tz = Tz - 2.0_dp * ea * real(bz, dp) * Sz(az + 1, bz - 1)
                        if (az > 0) Tz = Tz - 2.0_dp * eb * real(az, dp) * Sz(az - 1, bz + 1)
                        if (az > 0 .and. bz > 0) Tz = Tz + real(az * bz, dp) * Sz(az - 1, bz - 1)

                        T_car(ia, ib) = T_car(ia, ib) + 0.5_dp * pref_ovl * ( &
                            Tx * Sy(ay, by) * Sz(az, bz) + &
                            Sx(ax, bx) * Ty * Sz(az, bz) + &
                            Sx(ax, bx) * Sy(ay, by) * Tz )
                    end do
                end do

                ! Nuclear attraction V_ne via 1D Rys quadrature on (e, 0)
                pref_nuc = -val * (2.0_dp * PI_DP / p)
                do icen = 1, ncenter
                    Zc = a(icen)%charge
                    if (abs(Zc) <= 1.0e-14_dp) cycle
                    PC = Pxyz - [ a(icen)%x, a(icen)%y, a(icen)%z ]
                    T_c = p * dot_product(PC, PC)
                    call eri_rys_roots_weights(nrys, T_c, u(1:nrys), w(1:nrys))

                    Vx(1:nrys, 0) = 1.0_dp
                    Vy(1:nrys, 0) = 1.0_dp
                    Vz(1:nrys, 0) = Zc * pref_nuc * w(1:nrys)

                    if (Lab >= 1) then
                        do r = 1, nrys
                            Vx(r, 1) = (PA(1) - u(r) * PC(1))
                            Vy(r, 1) = (PA(2) - u(r) * PC(2))
                            Vz(r, 1) = (PA(3) - u(r) * PC(3)) * Vz(r, 0)
                        end do
                        do le = 1, Lab - 1
                            do r = 1, nrys
                                b10 = inv2p * (1.0_dp - u(r))
                                c00x = PA(1) - u(r) * PC(1)
                                c00y = PA(2) - u(r) * PC(2)
                                c00z = PA(3) - u(r) * PC(3)
                                Vx(r, le + 1) = c00x * Vx(r, le) + real(le, dp) * b10 * Vx(r, le - 1)
                                Vy(r, le + 1) = c00y * Vy(r, le) + real(le, dp) * b10 * Vy(r, le - 1)
                                Vz(r, le + 1) = c00z * Vz(r, le) + real(le, dp) * b10 * Vz(r, le - 1)
                            end do
                        end do
                    end if

                    do idx_e = 1, nce
                        ex = e_lx(idx_e); ey = e_ly(idx_e); ez = e_lz(idx_e)
                        val = 0.0_dp
                        do r = 1, nrys
                            val = val + Vx(r, ex) * Vy(r, ey) * Vz(r, ez)
                        end do
                        V_e0(idx_e) = V_e0(idx_e) + val
                    end do
                end do
            end do
        end do

        ! HRR on V_e0 -> V_car(nca, ncb)
        call hrr_transfer(1, La, Lb, AB, V_e0(1:nce), 1, h0, h1, V_car(1:nca, 1:ncb), 1)

        ! Shell transform S_car, T_car, V_car -> S_act, T_act, V_act
        call transform_1e_block(env%shells(ish), env%shells(jsh), S_car(1:nca, 1:ncb), S_act(1:nba, 1:nbb), tmp_m)
        call transform_1e_block(env%shells(ish), env%shells(jsh), T_car(1:nca, 1:ncb), T_act(1:nba, 1:nbb), tmp_m)
        call transform_1e_block(env%shells(ish), env%shells(jsh), V_car(1:nca, 1:ncb), V_act(1:nba, 1:nbb), tmp_m)

        i0 = env%shells(ish)%bas_start
        j0 = env%shells(jsh)%bas_start
        do ib = 1, nbb
            nu = j0 + ib - 1
            do ia = 1, nba
                mu = i0 + ia - 1
                S_mat(mu, nu) = S_act(ia, ib)
                S_mat(nu, mu) = S_act(ia, ib)
                T_mat(mu, nu) = T_act(ia, ib)
                T_mat(nu, mu) = T_act(ia, ib)
                V_mat(mu, nu) = V_act(ia, ib)
                V_mat(nu, mu) = V_act(ia, ib)
            end do
        end do
    end do
    !$OMP END DO
    !$OMP END PARALLEL
end subroutine eri_calc_1e_STV

subroutine transform_1e_block(sha, shb, Mcar, Mact, tmp)
    type(eri_shell_t), intent(in) :: sha, shb
    real(dp), intent(in) :: Mcar(sha%ncar, shb%ncar)
    real(dp), intent(out) :: Mact(sha%nbas, shb%nbas)
    real(dp), intent(inout) :: tmp(MAX_CART, MAX_CART)

    if (.not. sha%needs_trans .and. .not. shb%needs_trans) then
        Mact = Mcar
        return
    end if
    if (sha%needs_trans) then
        call dgemm('T', 'N', sha%nbas, shb%ncar, sha%ncar, 1.0_dp, sha%Tmat, sha%ncar, &
                   Mcar, sha%ncar, 0.0_dp, tmp(1:sha%nbas, 1:shb%ncar), sha%nbas)
    else
        tmp(1:sha%nbas, 1:shb%ncar) = Mcar
    end if
    if (shb%needs_trans) then
        call dgemm('N', 'N', sha%nbas, shb%nbas, shb%ncar, 1.0_dp, tmp(1:sha%nbas, 1:shb%ncar), sha%nbas, &
                   shb%Tmat, shb%ncar, 0.0_dp, Mact, sha%nbas)
    else
        Mact = tmp(1:sha%nbas, 1:shb%nbas)
    end if
end subroutine transform_1e_block

subroutine eri_calc_HF_energy(E_tot, E_nn, E_kin, E_vne, E_J, E_K, ierr, show_prog_in)
    real(dp), intent(out) :: E_tot, E_nn, E_kin, E_vne, E_J, E_K
    integer, intent(out) :: ierr
    logical, intent(in), optional :: show_prog_in

    type(eri_env_t) :: env
    integer :: i, j, imo, ip, jp, ebas_i, ebas_j, nbas, naint, nbint, ibbeg, ibend
    real(dp) :: rij, occ
    real(dp), allocatable :: S_mat(:,:), T_mat(:,:), V_mat(:,:)
    real(dp), allocatable :: J_mat(:,:), K_mat(:,:), Ka_mat(:,:), Kb_mat(:,:)
    real(dp), allocatable :: Pt_loc(:,:), Pa_loc(:,:), Pb_loc(:,:)
    logical :: is_open, show_prog

    E_tot = 0.0_dp; E_nn = 0.0_dp; E_kin = 0.0_dp; E_vne = 0.0_dp; E_J = 0.0_dp; E_K = 0.0_dp
    ierr = 0
    show_prog = .false.; if (present(show_prog_in)) show_prog = show_prog_in

    if (show_prog) write(*,"(a)") " Preparing shell pairs and Cauchy-Schwarz bounds..."
    call eri_init(env, 1.0e-14_dp, ierr)
    if (ierr /= 0) return
    nbas = env%nbasis

    ! Nuclear-nuclear repulsion energy (skip ghost Bq atoms with charge == 0)
    E_nn = 0.0_dp
    do i = 1, ncenter
        if (abs(a(i)%charge) <= 1.0e-14_dp) cycle
        do j = i + 1, ncenter
            if (abs(a(j)%charge) <= 1.0e-14_dp) cycle
            rij = sqrt((a(i)%x - a(j)%x)**2 + (a(i)%y - a(j)%y)**2 + (a(i)%z - a(j)%z)**2)
            if (rij > 1.0e-12_dp) then
                E_nn = E_nn + a(i)%charge * a(j)%charge / rij
            end if
        end do
    end do

    ! Build density matrices in env's basis
    allocate(Pt_loc(nbas, nbas))
    Pt_loc = 0.0_dp
    is_open = (wfntype == 1 .or. wfntype == 2 .or. wfntype == 4)
    if (is_open) then
        allocate(Pa_loc(nbas, nbas), Pb_loc(nbas, nbas))
        Pa_loc = 0.0_dp
        Pb_loc = 0.0_dp
    end if

    if (.not. env%is_prim_only) then
        if (.not. allocated(Ptot)) then
            call eri_free(env)
            deallocate(Pt_loc)
            if (is_open) deallocate(Pa_loc, Pb_loc)
            ierr = 3
            return
        end if
        Pt_loc = Ptot(1:nbas, 1:nbas)
        if (is_open) then
            Pa_loc = Palpha(1:nbas, 1:nbas)
            Pb_loc = Pbeta(1:nbas, 1:nbas)
        end if
    else
        ! Primitive-only wavefunction (.wfn / .wfx): construct density in deduplicated primitive basis
        naint = nint(naelec)
        nbint = nint(nbelec)
        if (wfntype == 0 .and. imodwfn == 0) then
            do imo = 1, naint
                do ip = 1, nprims
                    ebas_i = env%prim_to_ebas(ip)
                    if (abs(CO(imo, ip)) == 0.0_dp) cycle
                    do jp = 1, nprims
                        ebas_j = env%prim_to_ebas(jp)
                        Pt_loc(ebas_i, ebas_j) = Pt_loc(ebas_i, ebas_j) + 2.0_dp * CO(imo, ip) * CO(imo, jp)
                    end do
                end do
            end do
        else if (wfntype == 1 .and. imodwfn == 0) then
            do ibbeg = 1, nmo
                if (MOtype(ibbeg) == 2) exit
            end do
            ibend = ibbeg - 1 + nbint
            do imo = 1, naint
                do ip = 1, nprims
                    ebas_i = env%prim_to_ebas(ip)
                    if (abs(CO(imo, ip)) == 0.0_dp) cycle
                    do jp = 1, nprims
                        ebas_j = env%prim_to_ebas(jp)
                        Pa_loc(ebas_i, ebas_j) = Pa_loc(ebas_i, ebas_j) + CO(imo, ip) * CO(imo, jp)
                    end do
                end do
            end do
            if (nbint > 0) then
                do imo = ibbeg, ibend
                    do ip = 1, nprims
                        ebas_i = env%prim_to_ebas(ip)
                        if (abs(CO(imo, ip)) == 0.0_dp) cycle
                        do jp = 1, nprims
                            ebas_j = env%prim_to_ebas(jp)
                            Pb_loc(ebas_i, ebas_j) = Pb_loc(ebas_i, ebas_j) + CO(imo, ip) * CO(imo, jp)
                        end do
                    end do
                end do
            end if
            Pt_loc = Pa_loc + Pb_loc
        else if (wfntype == 2 .and. imodwfn == 0) then
            do imo = 1, naint
                do ip = 1, nprims
                    ebas_i = env%prim_to_ebas(ip)
                    if (abs(CO(imo, ip)) == 0.0_dp) cycle
                    do jp = 1, nprims
                        ebas_j = env%prim_to_ebas(jp)
                        Pa_loc(ebas_i, ebas_j) = Pa_loc(ebas_i, ebas_j) + CO(imo, ip) * CO(imo, jp)
                    end do
                end do
            end do
            do imo = 1, nbint
                do ip = 1, nprims
                    ebas_i = env%prim_to_ebas(ip)
                    if (abs(CO(imo, ip)) == 0.0_dp) cycle
                    do jp = 1, nprims
                        ebas_j = env%prim_to_ebas(jp)
                        Pb_loc(ebas_i, ebas_j) = Pb_loc(ebas_i, ebas_j) + CO(imo, ip) * CO(imo, jp)
                    end do
                end do
            end do
            Pt_loc = Pa_loc + Pb_loc
        else
            do imo = 1, nmo
                occ = MOocc(imo)
                if (abs(occ) <= 1.0e-15_dp) cycle
                do ip = 1, nprims
                    ebas_i = env%prim_to_ebas(ip)
                    if (abs(CO(imo, ip)) == 0.0_dp) cycle
                    do jp = 1, nprims
                        ebas_j = env%prim_to_ebas(jp)
                        if (is_open) then
                            if (MOtype(imo) == 1) then
                                Pa_loc(ebas_i, ebas_j) = Pa_loc(ebas_i, ebas_j) + occ * CO(imo, ip) * CO(imo, jp)
                            else if (MOtype(imo) == 2) then
                                Pb_loc(ebas_i, ebas_j) = Pb_loc(ebas_i, ebas_j) + occ * CO(imo, ip) * CO(imo, jp)
                            else
                                Pa_loc(ebas_i, ebas_j) = Pa_loc(ebas_i, ebas_j) + 0.5_dp * occ * CO(imo, ip) * CO(imo, jp)
                                Pb_loc(ebas_i, ebas_j) = Pb_loc(ebas_i, ebas_j) + 0.5_dp * occ * CO(imo, ip) * CO(imo, jp)
                            end if
                        else
                            Pt_loc(ebas_i, ebas_j) = Pt_loc(ebas_i, ebas_j) + occ * CO(imo, ip) * CO(imo, jp)
                        end if
                    end do
                end do
            end do
            if (is_open) Pt_loc = Pa_loc + Pb_loc
        end if
    end if

    if (show_prog) write(*,"(a)") " Evaluating one-electron integrals (S, T, V_ne)..."
    allocate(S_mat(nbas, nbas), T_mat(nbas, nbas), V_mat(nbas, nbas), J_mat(nbas, nbas))
    call eri_calc_1e_STV(env, S_mat, T_mat, V_mat)

    E_kin = sum(Pt_loc * T_mat)
    E_vne = sum(Pt_loc * V_mat)

    if (show_prog) write(*,"(a)") " Evaluating two-electron integrals (J, K)..."
    if (.not. is_open) then
        allocate(K_mat(nbas, nbas))
        call eri_build_JK(env, Pt_loc, J_mat=J_mat, K_mat=K_mat, thresh_in=1.0e-13_dp, show_prog_in=show_prog)
        E_J =  0.5_dp  * sum(Pt_loc * J_mat)
        E_K = -0.25_dp * sum(Pt_loc * K_mat)
        deallocate(K_mat)
    else
        allocate(Ka_mat(nbas, nbas), Kb_mat(nbas, nbas))
        call eri_build_JK_uhf(env, Pt_loc, Pa_loc, Pb_loc, J_mat, Ka_mat, Kb_mat, &
                              thresh_in=1.0e-13_dp, show_prog_in=show_prog)
        E_J =  0.5_dp * sum(Pt_loc * J_mat)
        E_K = -0.5_dp * (sum(Pa_loc * Ka_mat) + sum(Pb_loc * Kb_mat))
        deallocate(Ka_mat, Kb_mat, Pa_loc, Pb_loc)
    end if

    E_tot = E_nn + E_kin + E_vne + E_J + E_K

    deallocate(Pt_loc, S_mat, T_mat, V_mat, J_mat)
    call eri_free(env)
end subroutine eri_calc_HF_energy

end module eri_mod

!===============================================================================
! Top-Level Multiwfn Subroutines: Hartree-Fock Energy Evaluation
!===============================================================================
subroutine calc_HF_energy_val(E_tot, E_nn, E_kin, E_vne, E_J, E_K, ierr)
    use eri_mod
    implicit none
    real(dp), intent(out) :: E_tot, E_nn, E_kin, E_vne, E_J, E_K
    integer, intent(out) :: ierr

    call eri_calc_HF_energy(E_tot, E_nn, E_kin, E_vne, E_J, E_K, ierr, show_prog_in=.false.)
end subroutine calc_HF_energy_val

subroutine calc_HF_energy
    use eri_mod
    use defvar
    use util
    implicit none
    real(dp) :: E_tot, E_nn, E_kin, E_vne, E_J, E_K, E_1e, E_2e, E_pot, trPS, virial
    integer :: ierr, iwall1, iwall2
    logical :: has_ecp

    if (ifPBC /= 0) then
        write(*,*) "Warning: Periodic boundary conditions (PBC) are not supported in HF energy evaluation!"
    end if
    has_ecp = any(abs(a(:)%charge - real(a(:)%index, dp)) > 1.0e-3_dp .and. a(:)%index > 0)
    if (has_ecp) then
        write(*,*) "Warning: Effective core potential (ECP) detected (nuclear charge < atomic number)."
        write(*,*) "ECP 1e pseudopotential terms are not included, so total energy will differ from ECP reference."
    end if
    if (wfntype >= 3) then
        write(*,*) "Note: Multiconfiguration / natural orbital wavefunction detected; " // &
                   "computing single-determinant-like HF energy expression from 1-RDM."
    end if
    if (nEDFprims > 0) then
        write(*,*) "Warning: EDF core density is present; EDF electrons are not included in AO basis ERI energy."
    end if

    write(*,*)
    write(*,"(a)") " Calculating Hartree-Fock energy using native two-electron integral engine..."
    call walltime(iwall1)
    call eri_calc_HF_energy(E_tot, E_nn, E_kin, E_vne, E_J, E_K, ierr, show_prog_in=.true.)
    call walltime(iwall2)

    if (ierr /= 0) then
        write(*,"(a,i4)") " Error: Failed to compute Hartree-Fock energy, error code:", ierr
        return
    end if

    E_1e  = E_kin + E_vne
    E_2e  = E_J + E_K
    E_pot = E_nn + E_vne + E_2e
    if (abs(E_kin) > 1.0e-12_dp) then
        virial = -E_pot / E_kin
    else
        virial = 0.0_dp
    end if

    if (allocated(Sbas) .and. allocated(Ptot)) then
        trPS = sum(Sbas * Ptot)
        write(*,"(' Tr(P*S) / Nelec           :',2f16.8)") trPS, nelec
    end if
    write(*,"(' Nuclear repulsion (E_nn)  :',f22.12,' Hartree')") E_nn
    write(*,"(' Kinetic energy (E_T)      :',f22.12,' Hartree')") E_kin
    write(*,"(' Nuclear attraction (E_Vne):',f22.12,' Hartree')") E_vne
    write(*,"(' One-electron energy (E_1e):',f22.12,' Hartree')") E_1e
    write(*,"(' Coulomb energy (E_J)      :',f22.12,' Hartree')") E_J
    write(*,"(' HF Exchange energy (E_K)  :',f22.12,' Hartree')") E_K
    write(*,"(' Two-electron energy (E_2e):',f22.12,' Hartree')") E_2e
    write(*,"(' Total HF energy (E_tot)   :',f22.12,' Hartree')") E_tot
    write(*,"(' Virial ratio (-V/T)       :',f22.12)") virial
    if (abs(totenergy) > 1.0e-8_dp) then
        write(*,"(' Reference total energy    :',f22.12,' Hartree')") totenergy
        write(*,"(' E_tot - Reference         :',1PE22.10,' Hartree')") E_tot - totenergy
    end if
    write(*,"(' Calculation took wall time:',i10,' s')") iwall2 - iwall1
end subroutine calc_HF_energy
