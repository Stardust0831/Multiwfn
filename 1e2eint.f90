!===============================================================================
! Efficient one- and two-electron integral engine, with OpenMP parallelization
! Used in quantum chemistry calculations and analyses related to electronic energy
! Pure Fortran 2008 (compatible with ifort, ifx, and gfortran)
!
! Scope:
!   - Angular momentum up to L = 5 (s, p, d, f, g, h), Cartesian and spherical
!   - Shared shell/pair environment (eri_env_t), Boys function F_m(T) (m=0..24),
!     and Rys quadrature (analytical n=1..2, Chebyshev/Stieltjes + GH n=3..11)
!   - Two-electron integrals (ERI):
!       * Standard 1/r12 and range-separated erf(omega*r12)/r12 & erfc/r12
!       * Contracted HGP/OS fast kernels for (ss|ss)..(pp|pp) (L <= 1) and
!         general contracted Rys + outside-contraction HRR kernel (all L <= 5)
!       * Cauchy-Schwarz & density-weighted screening, direct OpenMP J/K
!         builders (RHF, UHF, ROHF, masks, batched antisymmetric K), optional
!         in-core 8-fold packed ERI array, and MO-basis (ij|kl) & J_ij/K_ij
!   - One-electron integrals (matching eri_env_t's exact AO basis):
!       * Overlap S, kinetic energy T, and nuclear attraction V_ne (with
!         optional atom-resolved V_atom) via Obara-Saika & Rys+HRR
!       * Scalar semi-local effective core potential (ECP) integrals (up to
!         ECP L <= 5, reusing Lebedev-Laikov.F for exact angular tables)
!   - Hartree-Fock energy evaluator (eri_calc_HF_energy / calc_HF_energy)
!===============================================================================

module eri_mod
use, intrinsic :: iso_fortran_env, only: dp => real64, qp => real128, i8 => int64
use defvar
use util
implicit none
private

public :: dp, i8
public :: MAX_L, MAX_CART, MAX_RYS, MAX_BOYS_M, MAX_ECP_L
public :: RS_FULL, RS_LR, RS_SR
public :: eri_shell_t, eri_pair_t, eri_env_t, eri_work_t, ecp_atom_t
public :: eri_init, eri_free, eri_work_init, eri_work_free, eri_ecp_free
public :: eri_boys_eval, eri_boys_eval_rs, eri_rys_roots_weights
public :: eri_shell_quartet, eri_general_cart_L
public :: eri_build_JK, eri_build_JK_uhf, eri_build_K_batch, eri_build_JK_batch, eri_build_incore
public :: eri_write_ao_txt, eri_calc_mo_quartet, eri_calc_mo_JK_pairs
public :: eri_calc_1e_STV, eri_calc_1e_SAP, eri_calc_1e_ECP, eri_calc_HF_energy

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

! Scalar semi-local ECP parameters (exact angular tables via Lebedev-Laikov.F)
integer, parameter :: MAX_ECP_L    = 5    ! Max ECP projector L (s,p,d,f,g,h)
integer, parameter :: ECP_LMAX_Y   = 10   ! max(2*MAX_L, MAX_L + MAX_ECP_L)
integer, parameter :: ECP_NY_TOT   = (ECP_LMAX_Y + 1)**2  ! 121
integer, parameter :: ECP_NMON     = 286  ! Total 3D monomials of degree <= 10
integer, parameter :: ECP_LEB_NPTS = 194  ! Lebedev order 23 >= 2*(MAX_L + MAX_ECP_L)

!-------------------------------------------------------------------------------
! Global runtime-initialized math tables (initialized once safely)
!-------------------------------------------------------------------------------
logical, save :: math_inited = .false.
logical, save :: rys_n_inited(MAX_RYS) = .false.
logical, save :: ecp_inited = .false.

! Precomputed ECP angular & radial quadrature tables (initialized lazily)
real(dp), save :: ecp_leb_x(ECP_LEB_NPTS), ecp_leb_y(ECP_LEB_NPTS)
real(dp), save :: ecp_leb_z(ECP_LEB_NPTS), ecp_leb_w(ECP_LEB_NPTS)
real(dp), save :: ecp_leb_S(ECP_NY_TOT, ECP_LEB_NPTS)
real(dp), save :: ecp_ang1(ECP_NY_TOT, ECP_NMON)
real(dp), save :: ecp_gl_x(GL_NPAN), ecp_gl_w(GL_NPAN)
real(dp), save :: ecp_binom(0:2*MAX_L, 0:2*MAX_L)
integer,  save :: ecp_mono_idx(0:2*MAX_L, 0:2*MAX_L, 0:2*MAX_L)
integer,  save :: ecp_mono_lx(ECP_NMON), ecp_mono_ly(ECP_NMON), ecp_mono_lz(ECP_NMON)
integer,  save :: ecp_mono_off(0:2*MAX_L + 1)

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
! [PUBLIC TYPE] eri_shell_t: Single contracted (or uncontracted .wfn/.wfx) shell
!   descriptor, including exponents, first-component contraction coefficients,
!   and canonical-Cartesian -> Multiwfn-AO transformation matrix Tmat(ncar,nbas).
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

! [INTERNAL TYPE] eri_prim_pair_t: Precomputed Gaussian product data for one
!   surviving primitive pair (ip, jp) belonging to an eri_pair_t shell pair.
type :: eri_prim_pair_t
    real(dp) :: p = 0.0_dp
    real(dp) :: inv_2p = 0.0_dp
    real(dp) :: prefac = 0.0_dp  ! sqrt(2) * pi^(5/4) * ci * cj * Kab / p
    real(dp) :: Pxyz(3) = 0.0_dp
    real(dp) :: PA(3) = 0.0_dp
    real(dp) :: PB(3) = 0.0_dp
end type eri_prim_pair_t

! [PUBLIC TYPE] eri_pair_t: Screened shell pair (ish >= jsh) holding surviving
!   primitive pairs pp(:), center displacement AB = R_ish - R_jsh, and exact
!   Cauchy-Schwarz diagonal bound Q_val = sqrt(max |(ij|ij)|).
type :: eri_pair_t
    integer :: ish = 0
    integer :: jsh = 0
    integer :: npp = 0
    real(dp) :: Q_val = 0.0_dp   ! Cauchy-Schwarz bound sqrt(max |(ij|ij)|)
    real(dp) :: AB(3) = 0.0_dp
    type(eri_prim_pair_t), allocatable :: pp(:)
end type eri_pair_t

! [PUBLIC TYPE] eri_env_t: Complete integral environment built by eri_init from
!   Multiwfn's loaded wavefunction (shells, Schwarz-sorted pairs, Q_mat, and
!   primitive-to-basis map for .wfn/.wfx). Must be released with eri_free.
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

! [PUBLIC TYPE] eri_work_t: Thread-private heap scratch buffers for Rys/HRR
!   quartet evaluation and 4-index shell transformation. Allocate per OpenMP
!   thread via eri_work_init and release via eri_work_free.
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

! [PUBLIC TYPE] ecp_atom_t: Scalar semi-local effective core potential (ECP)
!   parameters for one center in standard Gaussian / BSE / PySCF difference-
!   channel convention:
!     U_ECP(r) = U_loc(r) + sum_{l >= 0} (U_l(r) - U_loc(r)) * P_l
!     U_chan(r) = sum_k coeffs(k) * r^(n_pow(k) - 2) * exp(-exps(k) * r^2)
!   where l_chan(k) = -1 denotes local U_loc and l_chan(k) = 0..MAX_ECP_L
!   denotes projector channel (U_l - U_loc). Release arrays via eri_ecp_free.
type :: ecp_atom_t
    integer :: center = 0                 ! Atom index in defvar::a (1..ncenter), or 0 to use coord(3)
    integer :: ncore  = 0                 ! Core electrons replaced (optional metadata)
    integer :: nterm  = 0                 ! Number of Gaussian ECP terms in arrays below
    real(dp) :: coord(3) = 0.0_dp         ! ECP center coordinates (Bohr); auto-read from a(center) if center > 0
    integer,  allocatable :: l_chan(:)    ! (nterm): -1 = local U_loc, 0..MAX_ECP_L = projector (U_l - U_loc)
    integer,  allocatable :: n_pow(:)     ! (nterm): radial power n in r^(n - 2) (n >= 0; typically 0, 1, 2)
    real(dp), allocatable :: exps(:)      ! (nterm): Gaussian exponents zeta_k (> 0, Bohr^-2)
    real(dp), allocatable :: coeffs(:)    ! (nterm): Expansion coefficients d_k (Hartree)
end type ecp_atom_t

! [INTERNAL TYPE] ecp_shang_t: Precomputed Type-2 angular projection tensor for
!   one active basis shell relative to one ECP center.
type :: ecp_shang_t
    real(dp), allocatable :: ang2(:,:,:,:) ! (ncar, 0:La, 0:lam_max, ny_proj)
end type ecp_shang_t

! Explicit interface to BLAS double-precision matrix multiplication (MKL/BLAS)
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
!-------------------------------------------------------------------------------
! [INTERNAL] ensure_math_init
! Purpose : Thread-safe one-time / lazy initialization of global math tables:
!           canonical Cartesian maps, Boys Taylor grid, GL48/GH quadrature
!           nodes, and Chebyshev Rys tables for n = 3..min(MAX_RYS, 2*L+1).
! Usage   : Called automatically by eri_init, eri_boys_eval, and
!           eri_rys_roots_weights; guarded by !$OMP CRITICAL (eri_math_init_lock).
! Args    : max_L_needed (in, opt) - Max shell L to prepare Rys tables for
!                                    (0..MAX_L; default: MAX_L)
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] init_cart_tables
! Purpose : Populate canonical Cartesian angular momentum tables (ncart_of_L,
!           cart_lx/ly/lz, cart_idx_map) for L = 0..2*MAX_L (10).
! Usage   : Called once by ensure_math_init. Canonical order enumerates
!           lx = L..0, ly = L-lx..0, lz = L-lx-ly (e.g. d: xx,xy,xz,yy,yz,zz).
! Args    : None
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] init_boys_table
! Purpose : Build double-precision reference table boys_tab(0:BOYS_TAB_M, 0:BOYS_NGRID)
!           on T in [0, 65.0] with step 0.05 (BOYS_TAB_M = 31).
! Usage   : Called once by ensure_math_init. Evaluates m = 31 via confluent
!           hypergeometric series (tol 1e-17) and fills m = 30..0 by exact
!           downward recursion.
! Args    : None
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [PUBLIC] eri_boys_eval
! Purpose : Evaluate standard Boys functions F_m(T) = int_0^1 t^(2m) exp(-T*t^2) dt
!           for all m = 0..mmax to ~1e-15 relative precision.
! Usage   : Uses small-T expansion (T < 1e-14), 7th-order Taylor interpolation on
!           boys_tab + downward recursion (T <= 65.0), and asymptotic upward
!           recursion (T > 65.0). Auto-initializes tables if needed; thread-safe.
! Args    : mmax (in)  - Maximum Boys order (0 <= mmax <= MAX_BOYS_M = 24)
!           T    (in)  - Non-negative Boys argument
!           F    (out) - Boys function values F(0:mmax)
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [PUBLIC] eri_boys_eval_rs
! Purpose : Evaluate standard (1/r12), long-range (erf(omega*r12)/r12), or
!           short-range (erfc(omega*r12)/r12) Boys functions for m = 0..mmax.
! Usage   : Uses Gaussian scaling theta = omega^2/(omega^2 + rho):
!           F_m^LR = sqrt(theta)*theta^m * F_m(theta*T); F_m^SR = F_m - F_m^LR.
!           Falls back to eri_boys_eval when rs_mode == RS_FULL or omega <= 0.
! Args    : mmax    (in)  - Maximum Boys order (0 <= mmax <= MAX_BOYS_M = 24)
!           T       (in)  - Boys argument rho * |P - Q|^2 (>= 0)
!           rho     (in)  - Reduced pair exponent p*q/(p + q) (> 0)
!           omega   (in)  - Range-separation attenuation parameter (Bohr^-1)
!           rs_mode (in)  - Operator selector: RS_FULL (0), RS_LR (1), RS_SR (2)
!           F       (out) - Modified Boys values F(0:mmax)
!-------------------------------------------------------------------------------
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
! [INTERNAL] tridiag_ql_qp
! Purpose : Quad-precision (real128) implicit-shift QL diagonalization of an
!           n x n symmetric tridiagonal matrix with ascending eigenvalue sort.
! Usage   : Used during initialization by init_gl32_and_gh (Gauss-Hermite) and
!           rys_stieltjes_exact (Jacobi matrix of Rys orthogonal polynomials).
! Args    : n (in)    - Matrix dimension
!           d (inout) - Diagonal entries on input; sorted eigenvalues on output
!           e (inout) - Subdiagonal in e(2:n) (e(1) ignored); destroyed on output
!           z (inout) - Identity on input; columns hold eigenvectors on output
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

!-------------------------------------------------------------------------------
! [INTERNAL] init_gl32_and_gh
! Purpose : Precompute quad-precision GL_NPAN-point (48-point) Gauss-Legendre
!           nodes/weights on [0, 1] (gl32_x, gl32_w) and asymptotic 2n-point
!           Gauss-Hermite positive roots/weights (gh_u, gh_w, rys_tgh) for
!           n = 1..MAX_RYS.
! Usage   : Called once by ensure_math_init; supplies quadrature nodes for
!           rys_stieltjes_exact and large-T asymptotics for eri_rys_roots_weights.
! Args    : None
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] rys_stieltjes_exact
! Purpose : Compute exact n-point Rys quadrature roots u = t^2 in [0, 1] and
!           weights w for weight exp(-T*t^2) on [0, 1] in quad precision.
! Usage   : Runs discretized Stieltjes three-term recurrence over two GL48
!           subpanels [0, tsplit] and [tsplit, tmax] followed by tridiag_ql_qp.
!           Called only at table-build time by init_rys_cheb_n.
! Args    : n (in)  - Number of Rys quadrature points (1..MAX_RYS)
!           T (in)  - Non-negative Rys argument
!           u (out) - Squared Rys roots u(1:n) in [0, 1]
!           w (out) - Rys quadrature weights w(1:n)
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] init_rys_cheb_n
! Purpose : Construct piecewise degree-RYS_DEG (17) Chebyshev interpolation
!           tables rys_cheb(n)%cu and %cw on [0, rys_tgh(n)] for order-n Rys
!           roots and weights.
! Usage   : Called lazily once per order n (3..MAX_RYS) inside ensure_math_init,
!           sampling Chebyshev nodes via rys_stieltjes_exact.
! Args    : n (in) - Rys quadrature order (3 <= n <= MAX_RYS)
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [PUBLIC] eri_rys_roots_weights
! Purpose : Evaluate n-point Rys quadrature squared roots u(r) = t_r^2 in [0, 1]
!           and weights w(r) satisfying sum_r w(r)*u(r)^m = F_m(T) (m = 0..2n-1).
! Usage   : Analytical Boys formulas for n = 1, 2; Clenshaw Chebyshev evaluation
!           for n >= 3 and T < rys_tgh(n); 2n-point Gauss-Hermite asymptotics for
!           T >= rys_tgh(n). Auto-initializes math tables if needed; thread-safe.
! Args    : n (in)  - Number of Rys roots (1 <= n <= MAX_RYS = 11)
!           T (in)  - Non-negative Rys argument
!           u (out) - Squared Rys roots u(1:n)
!           w (out) - Rys quadrature weights w(1:n)
!-------------------------------------------------------------------------------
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
!-------------------------------------------------------------------------------
! [INTERNAL] eri_gensphcartab
! Purpose : Generate Multiwfn's spherical-to-Cartesian transformation matrices
!           (5D->6D, 7F->10F, 9G->15G, 11H->21H), matching sub.f90 gensphcartab.
! Usage   : Called by eri_init to assemble env%shells(ish)%Tmat for spherical
!           shells (shtype <= -2).
! Args    : iprog (in)  - Cartesian 15G ordering: 1 = .fch/.mwfn, 2 = .molden
!           matd  (out) - 6x5   Cartesian-to-spherical matrix for L = 2 (d)
!           matf  (out) - 10x7  Cartesian-to-spherical matrix for L = 3 (f)
!           matg  (out) - 15x9  Cartesian-to-spherical matrix for L = 4 (g)
!           math  (out) - 21x11 Cartesian-to-spherical matrix for L = 5 (h)
!-------------------------------------------------------------------------------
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
!-------------------------------------------------------------------------------
! [PUBLIC] eri_work_init
! Purpose : Allocate thread-private heap scratch arrays inside eri_work_t for
!           general Rys/HRR quartet evaluation and 4-index shell transformation.
! Usage   : Call once per OpenMP thread (before quartet loops) passing env%max_L
!           to minimize footprint (~12 MB/thread at MAX_L = 5). Safe to call on
!           an already-allocated workspace (frees old buffers first).
! Args    : work     (inout)   - Workspace struct to allocate
!           max_L_in (in, opt) - Maximum shell L to size buffers for (0..MAX_L;
!                                default: MAX_L)
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [PUBLIC] eri_work_free
! Purpose : Deallocate all heap scratch arrays in an eri_work_t workspace.
! Usage   : Call before exiting an OpenMP parallel region or releasing a local
!           workspace. Safe no-op if work is not allocated.
! Args    : work (inout) - Workspace struct to deallocate
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [PUBLIC] eri_free
! Purpose : Release all shell, shell-pair, primitive-pair, Schwarz, and mapping
!           arrays inside an eri_env_t and reset metadata/initialized flag.
! Usage   : Call when finished with an eri_env_t (also called automatically at
!           the start of eri_init). Safe on uninitialized environments.
! Args    : env (inout) - ERI environment struct to deallocate
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [PUBLIC] eri_init
! Purpose : Initialize an eri_env_t integral environment from Multiwfn's loaded
!           wavefunction in defvar, supporting both contracted basis files
!           (.fch/.mwfn/.molden/.gms) and primitive-only files (.wfn/.wfx).
! Usage   : Builds env%shells (with canonical-Cartesian -> AO Tmat), screens
!           primitive and shell pairs (ish >= jsh), evaluates exact Cauchy-
!           Schwarz bounds Q_val = sqrt(max |(ij|ij)|) in OpenMP parallel, and
!           sorts env%pairs descending by Q_val for early cutoff. Release with
!           eri_free when done.
! Args    : env          (inout)    - ERI environment to populate
!           pair_tol_in  (in, opt)  - Primitive-pair overlap screening tolerance
!                                     (default: 1.0e-14_dp)
!           ierr         (out, opt) - Status: 0 = OK, 1 = shell L > MAX_L,
!                                     2 = no basis/primitive wavefunction loaded
!           show_prog_in (in, opt)  - Show Multiwfn showprog bar during Schwarz
!                                     bound computation (default: .false.)
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] sort_pair_idx_desc
! Purpose : Recursive in-place quicksort ordering index array idx(lo:hi) by
!           descending pairs(idx(:))%Q_val (Cauchy-Schwarz bound).
! Usage   : Called by eri_init so direct quartet loops can early-exit on jpair.
! Args    : pairs (in)    - Shell-pair array providing Q_val sort keys
!           idx   (inout) - Index permutation array sorted in place
!           lo,hi (in)    - Inclusive index bounds of current partition
!-------------------------------------------------------------------------------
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
!-------------------------------------------------------------------------------
! [INTERNAL] eri_ssss
! Purpose : Specialized contracted kernel for (ss|ss) shell quartets.
! Usage   : Dispatched by eval_cart_quartet when (La,Lb,Lc,Ld) = (0,0,0,0).
! Args    : pab, pcd (in)  - Bra and ket s-s shell pairs
!           out      (out) - Contracted (ss|ss) integral out(1)
!           omega    (in)  - Range-separation parameter (Bohr^-1)
!           rs_mode  (in)  - Operator mode: RS_FULL, RS_LR, or RS_SR
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] eri_psss
! Purpose : Specialized contracted Obara-Saika kernel for (ps|ss) / (sp|ss).
! Usage   : Dispatched by eval_cart_quartet when exactly one shell has L = 1.
! Args    : pab, pcd (in)  - Bra (p+s) and ket (s+s) shell pairs
!           swap_ab  (in)  - .false. if p is pab%ish (PA); .true. if pab%jsh (PB)
!           out      (out) - Contracted integrals out(1:3) for (px, py, pz)
!           omega    (in)  - Range-separation parameter (Bohr^-1)
!           rs_mode  (in)  - Operator mode: RS_FULL, RS_LR, or RS_SR
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] eri_ppss
! Purpose : Specialized contracted HGP kernel for (pp|ss) shell quartets.
! Usage   : Contracts (ps|ss) and (ds|ss) inside primitive loops, then applies
!           bra HRR once outside contraction. Dispatched by eval_cart_quartet.
! Args    : pab, pcd (in)  - Bra (p,p) and ket (s,s) shell pairs
!           out      (out) - Integrals out(1:3, 1:3) in (x,y,z) order
!           omega    (in)  - Range-separation parameter (Bohr^-1)
!           rs_mode  (in)  - Operator mode: RS_FULL, RS_LR, or RS_SR
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] eri_psps
! Purpose : Specialized contracted Obara-Saika kernel for (ps|ps) and its
!           bra/ket swapped variants (sp|ps), (ps|sp), (sp|sp).
! Usage   : Dispatched by eval_cart_quartet when one bra and one ket shell is p.
! Args    : pab, pcd        (in)  - Bra and ket p+s shell pairs
!           swap_ab,swap_cd (in)  - Select PB instead of PA on bra / ket
!           out             (out) - Integrals out(1:3, 1:3) indexed (p_bra, p_ket)
!           omega           (in)  - Range-separation parameter (Bohr^-1)
!           rs_mode         (in)  - Operator mode: RS_FULL, RS_LR, or RS_SR
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] eri_ppps
! Purpose : Specialized contracted HGP kernel for (pp|ps) / (pp|sp) quartets.
! Usage   : Contracts (ps|ps) and (ds|ps) inside primitive loops, then applies
!           bra HRR once outside contraction. Dispatched by eval_cart_quartet.
! Args    : pab, pcd (in)  - Bra (p,p) and ket (p+s) shell pairs
!           swap_cd  (in)  - .false. if ket p is pcd%ish; .true. if pcd%jsh
!           out      (out) - Integrals out(1:3, 1:3, 1:3) indexed (a, b, c)
!           omega    (in)  - Range-separation parameter (Bohr^-1)
!           rs_mode  (in)  - Operator mode: RS_FULL, RS_LR, or RS_SR
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] eri_pppp
! Purpose : Specialized contracted HGP kernel for (pp|pp) shell quartets.
! Usage   : Contracts (ps|ps), (ds|ps), (ps|ds), (ds|ds) over primitive pairs,
!           then applies ket HRR and bra HRR outside contraction.
! Args    : pab, pcd (in)  - Bra (p,p) and ket (p,p) shell pairs
!           out      (out) - Integrals out(1:3, 1:3, 1:3, 1:3) indexed (a,b,c,d)
!           omega    (in)  - Range-separation parameter (Bohr^-1)
!           rs_mode  (in)  - Operator mode: RS_FULL, RS_LR, or RS_SR
!-------------------------------------------------------------------------------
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
!-------------------------------------------------------------------------------
! [INTERNAL] build_1d_rys_tables
! Purpose : Compute 2D Rys recurrence coefficients (B10, B01, B00, C00, Cp00)
!           for one primitive-pair quartet and fill 1D Rys VRR tables along
!           x, y, z via fill_1d_rys_axis.
! Usage   : Called inside primitive loops of eri_general_cart_L.
! Args    : Lab, Lcd   (in)    - Total bra (La+Lb) and ket (Lc+Ld) angular momenta
!           nrys       (in)    - Number of Rys roots: (Lab+Lcd)/2 + 1
!           u          (in)    - Squared Rys roots u(1:nrys) (scaled for RS_LR)
!           PA, QC, PQ (in)    - Center vectors P-A, Q-C, and P-Q (length 3)
!           p, q       (in)    - Combined bra and ket primitive exponents
!           Ix, Iy, Iz (inout) - 1D Rys tables filled on (1:nrys, 0:Lab, 0:Lcd)
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] fill_1d_rys_axis
! Purpose : Execute the 2-index Rys vertical recurrence relation along one
!           Cartesian axis to populate Iarr(1:nrys, 0:Lab, 0:Lcd).
! Usage   : Called for x, y, z axes by build_1d_rys_tables.
! Args    : Lab, Lcd, nrys         (in)    - Angular momentum limits & root count
!           C00,Cp00,B10,B01,B00   (in)    - Recurrence coefficients (1:nrys)
!           Iarr                   (inout) - 1D Rys integral table
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] hrr_transfer
! Purpose : Generic Head-Gordon-Pople horizontal recurrence relation (HRR)
!           mapping (M | e, 0) for |e| in [L1, L1+L2] to (M | a, b) for
!           |a| = L1, |b| = L2 via (a, b+1_i) = (a+1_i, b) + R12(i)*(a, b).
! Usage   : Applied outside primitive contraction in eri_general_cart_L (ket
!           and bra HRR) and eri_calc_1e_STV (1e nuclear attraction HRR).
! Args    : M                 (in)    - Leading batch dimension (rows)
!           L1, L2            (in)    - Target angular momenta on centers 1 & 2
!           R12               (in)    - Displacement vector R1 - R2 (length 3)
!           inp, ld_inp       (in)    - Input (M | e, 0) array and leading dim
!           work_buf0,buf1    (inout) - Ping-pong scratch matrices (>= M x max_hrr)
!           out, ld_out       (out/in)- Output (M | a, b) array and leading dim;
!                                       columns ordered ia + (ib-1)*ncart(L1)
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [PUBLIC] eri_general_cart_L
! Purpose : General contracted Rys-quadrature + outside-contraction HRR kernel
!           computing canonical Cartesian ERIs (a b | c d) for arbitrary
!           angular momenta 0 <= La, Lb, Lc, Ld <= MAX_L (5).
! Usage   : Contracts (e0|f0) via 1D Rys VRR over primitive pairs, then runs
!           ket and bra HRR once outside contraction. Caller should normally
!           ensure La >= Lb and Lc >= Ld (as eval_cart_quartet does) so HRR
!           uses minimal work and fits work%max_ne/max_hrr. Output is in
!           canonical Cartesian order BEFORE Tmat spherical/scaling transforms.
!           For AO-basis integrals, prefer eri_shell_quartet instead.
! Args    : La, Lb, Lc, Ld  (in)    - Shell angular momenta (0..MAX_L)
!           pab, pcd        (in)    - Precomputed bra and ket shell pairs
!           swap_ab,swap_cd (in)    - .true. if bra/ket shells are swapped vs
!                                     canonical pair orientation (pab%ish >= jsh)
!           out             (out)   - Canonical Cartesian ERIs indexed as
!                                     ia + (ib-1)*na + (ic-1)*na*nb + (id-1)*na*nb*nc
!           work            (inout) - Thread-private workspace (eri_work_init)
!           omega           (in)    - Range-separation parameter (Bohr^-1)
!           rs_mode         (in)    - Operator mode: RS_FULL, RS_LR, or RS_SR
!-------------------------------------------------------------------------------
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
!-------------------------------------------------------------------------------
! [PUBLIC] eri_shell_quartet
! Purpose : Primary single-quartet API. Evaluates contracted AO-basis ERIs
!           (ish, jsh | ksh, lsh) in Chemist's (Mulliken) notation, in
!           Multiwfn's exact AO ordering and spherical-harmonic convention.
! Usage   : Dispatches L <= 1 to fast HGP/OS kernels and L >= 2 to general
!           Rys+HRR, then applies 4-index Tmat transformation if needed.
!           Returns zeros if either shell pair was screened out in eri_init.
!           Caller must supply a thread-private eri_work_t inside OpenMP loops.
! Args    : env             (in)      - Initialized eri_env_t
!           ish,jsh,ksh,lsh (in)      - Shell indices (1..env%nshell), any order
!           buf             (out)     - AO ERIs in column-major order:
!                                       ia + (ib-1)*na + (ic-1)*na*nb + (id-1)*na*nb*nc
!                                       (size >= na*nb*nc*nd; (MAX_CART**2)**2 safe)
!           work            (inout)   - Thread-private workspace (eri_work_init)
!           omega_in        (in, opt) - Range-separation omega (default: 0.0_dp)
!           rs_mode_in      (in, opt) - RS_FULL (default), RS_LR, or RS_SR
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] eri_shell_quartet_pair
! Purpose : Fast internal quartet evaluator for pre-fetched canonical shell
!           pairs (pab%ish >= pab%jsh, pcd%ish >= pcd%jsh).
! Usage   : Avoids pair_idx lookup inside hot loops (eri_init, eri_build_*);
!           delegates directly to eri_shell_quartet_pair_ordered.
! Args    : env      (in)    - Initialized eri_env_t
!           pab, pcd (in)    - Pre-fetched bra and ket eri_pair_t objects
!           buf      (out)   - Output AO-basis quartet buffer
!           work     (inout) - Thread-private workspace
!           omega    (in)    - Range-separation parameter (Bohr^-1)
!           rs_mode  (in)    - Operator mode: RS_FULL, RS_LR, or RS_SR
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] eri_shell_quartet_pair_ordered
! Purpose : Evaluate AO-basis quartet for an explicitly ordered shell tuple
!           (ish, jsh | ksh, lsh) backed by precomputed pairs (pab, pcd).
! Usage   : Detects bra/ket swap flags, calls eval_cart_quartet for canonical
!           Cartesian ERIs, and invokes transform_quartet_4idx if any shell
!           requires spherical/scaling/reordering transformation (needs_trans).
! Args    : env             (in)    - Initialized eri_env_t
!           ish,jsh,ksh,lsh (in)    - Ordered shell indices matching pab & pcd
!           pab, pcd        (in)    - Underlying bra and ket shell pairs
!           buf             (out)   - Output AO-basis quartet buffer
!           work            (inout) - Thread-private workspace
!           omega           (in)    - Range-separation parameter (Bohr^-1)
!           rs_mode         (in)    - Operator mode: RS_FULL, RS_LR, or RS_SR
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] eval_cart_quartet
! Purpose : Dispatch canonical Cartesian quartet evaluation for arbitrary
!           (La, Lb, Lc, Ld) <= MAX_L.
! Usage   : Routes all 16 L <= 1 combinations to specialized HGP/OS kernels
!           (eri_ssss..eri_pppp) and higher-L quartets to eri_general_cart_L,
!           enforcing La >= Lb and Lc >= Ld inside Rys/HRR and permuting back.
! Args    : La,Lb,Lc,Ld     (in)    - Shell angular momenta
!           pab, pcd        (in)    - Precomputed bra and ket shell pairs
!           swap_ab,swap_cd (in)    - .true. if shell order is reversed vs pair
!           out             (out)   - Canonical Cartesian quartet buffer
!           work            (inout) - Thread-private workspace
!           omega           (in)    - Range-separation parameter (Bohr^-1)
!           rs_mode         (in)    - Operator mode: RS_FULL, RS_LR, or RS_SR
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] transpose_ab_33
! Purpose : In-place 3x3 transpose swapping bra p-shell indices in (pp|ss)/(ss|pp).
! Usage   : Called by eval_cart_quartet when swap_ab or swap_cd is .true.
! Args    : arr (inout) - 3x3 real(dp) block transposed in place
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] transpose_ab_33k
! Purpose : In-place transpose of axes (1, 2) of a (3, 3, k) block to swap bra
!           p-shell indices in (pp|ps) (k=3) and (pp|pp) (k=9).
! Usage   : Called by eval_cart_quartet when bra p-shells are swapped.
! Args    : k   (in)    - Trailing block dimension
!           arr (inout) - (3, 3, k) array transposed across first two indices
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] transpose_cd_933
! Purpose : In-place transpose of axes (2, 3) of a (9, 3, 3) block to swap ket
!           p-shell indices in (pp|pp).
! Usage   : Called by eval_cart_quartet when swap_cd is .true. for (pp|pp).
! Args    : arr (inout) - (9, 3, 3) array transposed across last two indices
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] transform_quartet_4idx
! Purpose : Transform a 4-index canonical Cartesian shell quartet
!           (nca, ncb, ncc, ncd) into Multiwfn AO basis (nba, nbb, nbc, nbd)
!           via sequential mode-1..4 BLAS dgemm contractions with sh%Tmat.
! Usage   : Called by eri_shell_quartet_pair_ordered when any shell has
!           needs_trans = .true.; copies untransformed modes directly.
! Args    : sha,shb,shc,shd (in)    - Four shell descriptors supplying Tmat
!           raw             (in)    - Input canonical Cartesian quartet
!           out             (out)   - Transformed AO-basis quartet
!           work            (inout) - Workspace providing tmp1, tmp2, tmp3
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] transform_mode2
! Purpose : Contract the middle dimension of a 3D tensor (n_left, n_mid_in, n_right)
!           with Tmat(n_mid_in, n_mid_out) via dgemm slices over 1..n_right.
! Usage   : Helper for modes 2 and 3 inside transform_quartet_4idx.
! Args    : n_left, n_mid_in, n_right, n_mid_out (in) - Tensor/matrix extents
!           Tmat (in)  - Transformation matrix (n_mid_in, n_mid_out)
!           inp  (in)  - Input tensor (n_left, n_mid_in, n_right)
!           out  (out) - Output tensor (n_left, n_mid_out, n_right)
!-------------------------------------------------------------------------------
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
!-------------------------------------------------------------------------------
! [INTERNAL] estimate_pair_work
! Purpose : O(npair) two-pointer pre-scan over descending-Q_val shell pairs to
!           estimate surviving (ipair, jpair <= ipair) quartet counts per ipair.
! Usage   : Called before OpenMP loops in direct builders when show_prog_in is
!           .true. to yield balanced 0-100% progress reporting.
! Args    : env        (in)  - Initialized eri_env_t (pairs sorted by Q_val)
!           q_cutoff   (in)  - Schwarz product threshold (Qab*Qcd >= q_cutoff)
!           n_est      (out) - Estimated inner-loop work per ipair (int64)
!           total_work (out) - Sum of n_est(1:env%npair) (int64)
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] update_pair_progress
! Purpose : Increment completed work count and invoke Multiwfn's showprog at
!           1% integer increments (<= 100 console updates per run).
! Usage   : Must be called inside an OpenMP CRITICAL region once per outer ipair.
! Args    : add_work, total_work (in)    - Work increment & total work (int64)
!           done_work            (inout) - Running completed work (int64)
!           last_pct             (inout) - Last displayed percentage (0..100)
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [INTERNAL] compute_pair_Pmax
! Purpose : Compute symmetric shell-pair infinity norms Pmax_pair(ish, jsh) =
!           max(|P(mu,nu)|, |P(nu,mu)|) and global max magnitude Pmax_global.
! Usage   : Used by eri_build_JK and eri_build_JK_uhf for density-weighted
!           Cauchy-Schwarz quartet screening.
! Args    : env         (in)  - Initialized eri_env_t
!           P           (in)  - AO density or pseudo-density matrix (nbasis,nbasis)
!           Pmax_pair   (out) - Shell-pair max norms (nshell, nshell)
!           Pmax_global (out) - Global maximum |P(mu,nu)|
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [PUBLIC] eri_build_JK
! Purpose : Direct OpenMP AO-driven builder for Coulomb and exchange matrices:
!             J_mat(mu,nu) = sum_{la,si} (mu nu | la si) P(la,si)
!             K_mat(mu,la) = sum_{nu,si} (mu nu | la si) P(nu,si)
!           using 8-fold ERI symmetry and density-weighted Schwarz screening.
! Usage   : Positive-sign K convention (for RHF total density Ptot:
!           F = H_core + J - 0.5*K, E_J = 0.5*Tr(P*J), E_K = -0.25*Tr(P*K)).
!           Set is_sym_in = .false. for non-symmetric P (transition densities,
!           atom row-blocks, rank-1 Ck*Cl^T). Supports standard 1/r12, RS_LR,
!           and RS_SR. Caveat: atom_mask_bra/ket are exact when identical
!           (single-fragment self-interaction); because the loop runs
!           jpair <= ipair, asymmetric masks skip swapped bra/ket pairs (use
!           masked P with is_sym_in = .false. for inter-fragment terms).
! Args    : env           (in)       - Initialized eri_env_t
!           P             (in)       - AO density/pseudo-density (nbasis,nbasis)
!           J_mat         (out, opt) - Coulomb matrix J[P] (nbasis,nbasis)
!           K_mat         (out, opt) - Exchange matrix K[P] (nbasis,nbasis)
!           do_J, do_K    (in, opt)  - Enable J / K build (default: .true. if
!                                      corresponding output matrix is present)
!           thresh_in     (in, opt)  - Screening threshold (default: 1.0e-12_dp)
!           omega_in      (in, opt)  - Range-separation omega (default: 0.0_dp)
!           rs_mode_in    (in, opt)  - RS_FULL (default), RS_LR, or RS_SR
!           is_sym_in     (in, opt)  - .true. if P == P^T (default: .true.)
!           atom_mask_bra (in, opt)  - Logical atom filter(1:ncenter) on bra
!           atom_mask_ket (in, opt)  - Logical atom filter(1:ncenter) on ket
!           show_prog_in  (in, opt)  - Show showprog progress bar (def: .false.)
!-------------------------------------------------------------------------------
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
! [PUBLIC] eri_build_K_batch
! Purpose : Batched direct OpenMP exchange builder for nmat antisymmetric AO
!           matrices (P_arr(:,:,m)^T = -P_arr(:,:,m)), computing:
!             K_arr(mu,la,m) = sum_{nu,si} (mu nu | la si) P_arr(nu,si,m)
!           for all m = 1..nmat in a single screened AO shell-quartet pass.
! Usage   : Designed for imaginary/magnetic perturbation densities (e.g. CPHF /
!           GIAO / ring-current exchange in deloc_aromat.f90). Uses cache-
!           contiguous (nmat, nbas, nbas) internal layout and antisymmetrizes
!           K_blk - K_blk^T on exit (so input P_arr(:,:,m) MUST be skew-symmetric).
! Args    : env          (in)      - Initialized eri_env_t
!           nmat         (in)      - Number of antisymmetric density matrices
!           P_arr        (in)      - Skew-symmetric matrices (nbasis,nbasis,nmat)
!           K_arr        (out)     - Exchange matrices (nbasis,nbasis,nmat)
!           thresh_in    (in, opt) - Screening threshold (default: 1.0e-12_dp)
!           omega_in     (in, opt) - Range-separation omega (default: 0.0_dp)
!           rs_mode_in   (in, opt) - RS_FULL (default), RS_LR, or RS_SR
!           show_prog_in (in, opt) - Show showprog progress bar (default: .false.)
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

!-------------------------------------------------------------------------------
! [PUBLIC] eri_build_JK_batch
! Purpose : Batched direct OpenMP builder for nmat symmetric AO matrices
!           (P_arr(:,:,m)^T == P_arr(:,:,m)), simultaneously computing:
!             J_arr(mu,nu,m) = sum_{la,si} (mu nu | la si) P_arr(la,si,m)
!             K_arr(mu,la,m) = sum_{nu,si} (mu nu | la si) P_arr(nu,si,m)
!           for all m = 1..nmat in a single screened AO shell-quartet pass.
! Usage   : Shares AO ERI evaluation across nmat symmetric densities (e.g.
!           rank-1 MO densities C(:,i)*C(:,i)^T in eri_calc_mo_JK_pairs),
!           reducing MO J/K pair scaling from O(N^4 M^2) to O(N^4 M). Uses
!           cache-contiguous (nmat, nbas, nbas) internal layout and symmetrizes
!           on exit. Supports RS_FULL, RS_LR, and RS_SR.
! Args    : env           (in)       - Initialized eri_env_t
!           nmat          (in)       - Number of symmetric density matrices
!           P_arr         (in)       - Symmetric matrices (nbasis,nbasis,nmat)
!           J_arr         (out, opt) - Coulomb matrices (nbasis,nbasis,nmat)
!           K_arr         (out, opt) - Exchange matrices (nbasis,nbasis,nmat)
!           do_J, do_K    (in, opt)  - Enable J / K build (default: .true. if
!                                      corresponding output array is present)
!           thresh_in     (in, opt)  - Screening threshold (default: 1.0e-12_dp)
!           omega_in      (in, opt)  - Range-separation omega (default: 0.0_dp)
!           rs_mode_in    (in, opt)  - RS_FULL (default), RS_LR, or RS_SR
!           show_prog_in  (in, opt)  - Show showprog bar (default: .false.)
!           prog_range_in (in, opt)  - Optional [start_pct, end_pct] subrange
!                                      within 0..100 for multi-batch progress
!-------------------------------------------------------------------------------
subroutine eri_build_JK_batch(env, nmat, P_arr, J_arr, K_arr, do_J, do_K, &
                              thresh_in, omega_in, rs_mode_in, show_prog_in, prog_range_in)
    type(eri_env_t), intent(in) :: env
    integer, intent(in) :: nmat
    real(dp), intent(in) :: P_arr(env%nbasis, env%nbasis, nmat)
    real(dp), intent(out), optional :: J_arr(env%nbasis, env%nbasis, nmat)
    real(dp), intent(out), optional :: K_arr(env%nbasis, env%nbasis, nmat)
    logical, intent(in), optional :: do_J, do_K, show_prog_in
    real(dp), intent(in), optional :: thresh_in, omega_in
    integer, intent(in), optional :: rs_mode_in, prog_range_in(2)

    logical :: want_J, want_K, show_prog
    real(dp) :: thresh, omega, Pmax_glob, Qab, Qcd, Qmax_all, dmax, w_q, val, val2, pval, j_fac, q_cut
    integer :: rs_mode, ipair, jpair, ish, jsh, ksh, lsh, m
    integer :: i0, j0, k0, l0, nba, nbb, nbc, nbd, ia, ib, ic, id, idx
    integer :: mu, nu, la, si, nbas, p_start, p_end, last_pct, pct
    integer(i8) :: total_work, done_work
    integer(i8), allocatable :: n_est(:)
    real(dp), allocatable :: Pmax_sh(:,:), P_blk(:,:,:), J_blk(:,:,:), K_blk(:,:,:)
    real(dp), allocatable :: J_loc(:,:,:), K_loc(:,:,:), q_buf(:)
    type(eri_work_t) :: work_loc

    want_J = .true.; if (present(do_J)) want_J = do_J
    want_K = .true.; if (present(do_K)) want_K = do_K
    if (.not. present(J_arr)) want_J = .false.
    if (.not. present(K_arr)) want_K = .false.
    if (.not. (want_J .or. want_K)) return

    thresh    = 1.0e-12_dp; if (present(thresh_in)) thresh = thresh_in
    omega     = 0.0_dp;     if (present(omega_in)) omega = omega_in
    rs_mode   = RS_FULL;    if (present(rs_mode_in)) rs_mode = rs_mode_in
    show_prog = .false.;    if (present(show_prog_in)) show_prog = show_prog_in
    p_start = 0; p_end = 100
    if (present(prog_range_in)) then
        p_start = max(0, min(100, prog_range_in(1)))
        p_end   = max(p_start, min(100, prog_range_in(2)))
    end if

    nbas = env%nbasis
    if (want_J) J_arr = 0.0_dp
    if (want_K) K_arr = 0.0_dp
    if (.not. env%initialized .or. env%npair == 0 .or. nmat <= 0) then
        if (show_prog .and. (p_end > p_start .or. p_end == 100)) call showprog(p_end, 100)
        return
    end if

    allocate(Pmax_sh(env%nshell, env%nshell), P_blk(nmat, nbas, nbas))
    if (want_J) then
        allocate(J_blk(nmat, nbas, nbas))
        J_blk = 0.0_dp
    end if
    if (want_K) then
        allocate(K_blk(nmat, nbas, nbas))
        K_blk = 0.0_dp
    end if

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
        do jsh = 1, ish
            j0 = env%shells(jsh)%bas_start; nbb = env%shells(jsh)%nbas
            pval = maxval(abs(P_blk(1:nmat, i0:i0+nba-1, j0:j0+nbb-1)))
            Pmax_sh(ish, jsh) = pval
            Pmax_sh(jsh, ish) = pval
            if (pval > Pmax_glob) Pmax_glob = pval
        end do
    end do
    if (Pmax_glob == 0.0_dp) then
        deallocate(Pmax_sh, P_blk)
        if (want_J) deallocate(J_blk)
        if (want_K) deallocate(K_blk)
        if (show_prog .and. (p_end > p_start .or. p_end == 100)) call showprog(p_end, 100)
        return
    end if
    Qmax_all = env%pairs(1)%Q_val

    j_fac = 1.0_dp
    if (want_J) j_fac = 4.0_dp

    if (show_prog) then
        allocate(n_est(env%npair))
        q_cut = (thresh * 0.1_dp) / (j_fac * Pmax_glob)
        call estimate_pair_work(env, q_cut, n_est, total_work)
        done_work = 0_i8
        last_pct = p_start
        if (p_start == 0) call showprog(0, 100)
    else
        allocate(n_est(1))
        n_est = 0_i8
        total_work = 0_i8
        done_work = 0_i8
        last_pct = p_start
    end if

    !$OMP PARALLEL PRIVATE(ipair, jpair, ish, jsh, ksh, lsh, Qab, Qcd, dmax, &
    !$OMP i0, j0, k0, l0, nba, nbb, nbc, nbd, w_q, ia, ib, ic, id, idx, mu, nu, la, si, &
    !$OMP m, val, val2, pct, J_loc, K_loc, q_buf, work_loc) &
    !$OMP SHARED(env, nmat, P_blk, J_blk, K_blk, Pmax_sh, Pmax_glob, Qmax_all, j_fac, &
    !$OMP thresh, omega, rs_mode, want_J, want_K, nbas, show_prog, p_start, p_end, &
    !$OMP n_est, total_work, done_work, last_pct) NUM_THREADS(nthreads)
    call eri_work_init(work_loc, env%max_L)
    allocate(q_buf((MAX_CART * MAX_CART)**2))
    if (want_J) then
        allocate(J_loc(nmat, nbas, nbas))
        J_loc = 0.0_dp
    end if
    if (want_K) then
        allocate(K_loc(nmat, nbas, nbas))
        K_loc = 0.0_dp
    end if

    !$OMP DO SCHEDULE(dynamic, 4)
    do ipair = 1, env%npair
        ish = env%pairs(ipair)%ish
        jsh = env%pairs(ipair)%jsh
        Qab = env%pairs(ipair)%Q_val
        if (Qab * Qmax_all * (j_fac * Pmax_glob) < thresh * 0.1_dp) then
            if (show_prog) then
                !$OMP CRITICAL (eri_jkbatch_prog)
                done_work = done_work + n_est(ipair)
                if (total_work > 0_i8) then
                    pct = p_start + int(min(int(p_end - p_start, i8), &
                                            (done_work * int(p_end - p_start, i8)) / total_work))
                    if (pct > last_pct) then
                        last_pct = pct
                        call showprog(last_pct, 100)
                    end if
                end if
                !$OMP END CRITICAL (eri_jkbatch_prog)
            end if
            cycle
        end if

        i0  = env%shells(ish)%bas_start
        j0  = env%shells(jsh)%bas_start
        nba = env%shells(ish)%nbas
        nbb = env%shells(jsh)%nbas

        do jpair = 1, ipair
            Qcd = env%pairs(jpair)%Q_val
            if (Qab * Qcd * (j_fac * Pmax_glob) < thresh * 0.1_dp) exit

            ksh = env%pairs(jpair)%ish
            lsh = env%pairs(jpair)%jsh
            dmax = 0.0_dp
            if (want_J) dmax = max(dmax, 4.0_dp * Pmax_sh(ish, jsh), 4.0_dp * Pmax_sh(ksh, lsh))
            if (want_K) dmax = max(dmax, Pmax_sh(ish, ksh), Pmax_sh(ish, lsh), &
                                         Pmax_sh(jsh, ksh), Pmax_sh(jsh, lsh))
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

                            if (want_J) then
                                val2 = 2.0_dp * val
                                do m = 1, nmat
                                    J_loc(m, mu, nu) = J_loc(m, mu, nu) + val2 * P_blk(m, la, si)
                                    J_loc(m, la, si) = J_loc(m, la, si) + val2 * P_blk(m, mu, nu)
                                end do
                            end if
                            if (want_K) then
                                do m = 1, nmat
                                    K_loc(m, mu, la) = K_loc(m, mu, la) + val * P_blk(m, nu, si)
                                    K_loc(m, nu, la) = K_loc(m, nu, la) + val * P_blk(m, mu, si)
                                    K_loc(m, mu, si) = K_loc(m, mu, si) + val * P_blk(m, nu, la)
                                    K_loc(m, nu, si) = K_loc(m, nu, si) + val * P_blk(m, mu, la)
                                end do
                            end if
                        end do
                    end do
                end do
            end do
        end do

        if (show_prog) then
            !$OMP CRITICAL (eri_jkbatch_prog)
            done_work = done_work + n_est(ipair)
            if (total_work > 0_i8) then
                pct = p_start + int(min(int(p_end - p_start, i8), &
                                        (done_work * int(p_end - p_start, i8)) / total_work))
                if (pct > last_pct) then
                    last_pct = pct
                    call showprog(last_pct, 100)
                end if
            end if
            !$OMP END CRITICAL (eri_jkbatch_prog)
        end if
    end do
    !$OMP END DO

    !$OMP CRITICAL (eri_jkbatch_accum)
    if (want_J) J_blk = J_blk + J_loc
    if (want_K) K_blk = K_blk + K_loc
    !$OMP END CRITICAL (eri_jkbatch_accum)

    if (want_J) deallocate(J_loc)
    if (want_K) deallocate(K_loc)
    deallocate(q_buf)
    call eri_work_free(work_loc)
    !$OMP END PARALLEL

    if (show_prog .and. last_pct < p_end) call showprog(p_end, 100)

    if (want_J) then
        do nu = 1, nbas
            do mu = 1, nbas
                do m = 1, nmat
                    J_arr(mu, nu, m) = J_blk(m, mu, nu) + J_blk(m, nu, mu)
                end do
            end do
        end do
        deallocate(J_blk)
    end if
    if (want_K) then
        do la = 1, nbas
            do mu = 1, nbas
                do m = 1, nmat
                    K_arr(mu, la, m) = K_blk(m, mu, la) + K_blk(m, la, mu)
                end do
            end do
        end do
        deallocate(K_blk)
    end if
    deallocate(Pmax_sh, P_blk, n_est)
end subroutine eri_build_JK_batch

!-------------------------------------------------------------------------------
! [PUBLIC] eri_build_JK_uhf
! Purpose : Single-pass OpenMP direct builder for spin-unrestricted / ROHF
!           wavefunctions, computing J[Ptot_in], Ka[Pa_in], and Kb[Pb_in]
!           simultaneously from symmetric density matrices.
! Usage   : Positive-sign exchange convention: F_a = H_core + J - Ka,
!           F_b = H_core + J - Kb, E_J = 0.5*Tr(Ptot*J),
!           E_K = -0.5*(Tr(Pa*Ka) + Tr(Pb*Kb)). Faster than separate calls to
!           eri_build_JK because ERIs are evaluated only once.
! Args    : env                 (in)      - Initialized eri_env_t
!           Ptot_in,Pa_in,Pb_in (in)      - Symmetric total/alpha/beta densities
!           J_mat,Ka_mat,Kb_mat (out)     - Coulomb and alpha/beta exchange mats
!           thresh_in           (in, opt) - Screening threshold (def: 1.0e-12_dp)
!           omega_in            (in, opt) - Range-separation omega (def: 0.0_dp)
!           rs_mode_in          (in, opt) - RS_FULL (default), RS_LR, or RS_SR
!           show_prog_in        (in, opt) - Show showprog bar (default: .false.)
!-------------------------------------------------------------------------------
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
!-------------------------------------------------------------------------------
! [INTERNAL] pair_index_sym
! Purpose : Map unordered 1-based AO index pair (i, j) to canonical 64-bit
!           lower-triangular compound index max(i,j)*(max(i,j)-1)/2 + min(i,j).
! Usage   : Used by eri_build_incore for 8-fold symmetry-packed ERI addressing.
! Args    : i, j (in)  - 1-based AO indices
!           ij   (ret) - 64-bit compound pair index (integer(i8))
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [PUBLIC] eri_build_incore
! Purpose : Assemble all 8-fold symmetry-unique AO ERIs into a 1D packed array
!           eri_packed(1:nquart) in OpenMP parallel, where npair = N*(N+1)/2
!           and nquart = npair*(npair+1)/2 (64-bit indexing).
! Usage   : For small/medium bases (~100 MB at N=100, ~3.9 GB at N=250). Lookup
!           (mu nu | la si) via p1 = pair(mu,nu), p2 = pair(la,si),
!           idx4 = max(p1,p2)*(max(p1,p2)-1)/2 + min(p1,p2) in int64.
! Args    : env          (in)      - Initialized eri_env_t
!           eri_packed   (out)     - Allocatable 1D packed ERI array (allocated here)
!           thresh_in    (in, opt) - Schwarz cutoff Qab*Qcd (default: 1.0e-12_dp)
!           omega_in     (in, opt) - Range-separation omega (default: 0.0_dp)
!           rs_mode_in   (in, opt) - RS_FULL (default), RS_LR, or RS_SR
!           show_prog_in (in, opt) - Show showprog bar (default: .false.)
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [PUBLIC] eri_write_ao_txt
! Purpose : Stream all 8-fold symmetry-unique AO ERIs (ij|kl) (Chemist's
!           notation) with |val| >= prt_thresh directly to an already-opened
!           formatted Fortran unit in OpenMP parallel without allocating an
!           in-core 4D array.
! Usage   : Each emitted line uses canonical 8-fold indices satisfying
!           i >= j, k >= l, and pair(i,j) >= pair(k,l) in format
!           "(4i6,2x,ES22.12E3)". Because shell pairs are evaluated in
!           descending Cauchy-Schwarz order, output lines are grouped by shell
!           quartets rather than lexicographical AO order, while each unique
!           quartet is guaranteed to appear at most once.
! Args    : env          (in)      - Initialized eri_env_t
!           unit_out     (in)      - Open formatted output Fortran unit
!           prt_thresh   (in)      - Printing cutoff; omit |val| < prt_thresh
!                                    (if <= 0, emit all computed non-screened ERIs)
!           nwritten     (out)     - Total number of integrals written (int64)
!           thresh_in    (in, opt) - Optional explicit Schwarz cutoff override
!           omega_in     (in, opt) - Range-separation omega (default: 0.0_dp)
!           rs_mode_in   (in, opt) - RS_FULL (default), RS_LR, or RS_SR
!           show_prog_in (in, opt) - Show showprog bar (default: .false.)
!-------------------------------------------------------------------------------
subroutine eri_write_ao_txt(env, unit_out, prt_thresh, nwritten, thresh_in, &
                            omega_in, rs_mode_in, show_prog_in)
    type(eri_env_t), intent(in) :: env
    integer, intent(in) :: unit_out
    real(dp), intent(in) :: prt_thresh
    integer(i8), intent(out) :: nwritten
    real(dp), intent(in), optional :: thresh_in, omega_in
    integer, intent(in), optional :: rs_mode_in
    logical, intent(in), optional :: show_prog_in

    integer, parameter :: AO_BUF_SZ = 8192
    logical :: show_prog
    real(dp) :: q_thresh, omega, Qab, Qmax_all, val
    integer :: rs_mode, ipair, jpair, ish, jsh, ksh, lsh
    integer :: i0, j0, k0, l0, nba, nbb, nbc, nbd, ia, ib, ic, id, idx
    integer :: mu, nu, la, si, last_pct, nbuf, m
    integer(i8) :: p1, p2, total_work, done_work
    integer(i8), allocatable :: n_est(:)
    integer :: buf_i(AO_BUF_SZ), buf_j(AO_BUF_SZ), buf_k(AO_BUF_SZ), buf_l(AO_BUF_SZ)
    real(dp) :: buf_v(AO_BUF_SZ)
    real(dp), allocatable :: q_buf(:)
    type(eri_work_t) :: work_loc

    nwritten  = 0_i8
    show_prog = .false.; if (present(show_prog_in)) show_prog = show_prog_in
    omega     = 0.0_dp;  if (present(omega_in)) omega = omega_in
    rs_mode   = RS_FULL; if (present(rs_mode_in)) rs_mode = rs_mode_in

    if (prt_thresh > 0.0_dp) then
        q_thresh = 0.5_dp * prt_thresh
        if (present(thresh_in)) q_thresh = min(max(0.0_dp, thresh_in), q_thresh)
    else
        q_thresh = 0.0_dp
        if (present(thresh_in)) q_thresh = max(0.0_dp, thresh_in)
    end if

    if (.not. env%initialized .or. env%npair == 0) then
        if (show_prog) call showprog(100, 100)
        return
    end if

    Qmax_all = env%pairs(1)%Q_val
    if (show_prog) then
        allocate(n_est(env%npair))
        call estimate_pair_work(env, q_thresh, n_est, total_work)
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

    !$OMP PARALLEL PRIVATE(ipair, jpair, ish, jsh, ksh, lsh, Qab, i0, j0, k0, l0, &
    !$OMP nba, nbb, nbc, nbd, ia, ib, ic, id, idx, mu, nu, la, si, p1, p2, val, &
    !$OMP nbuf, m, buf_i, buf_j, buf_k, buf_l, buf_v, q_buf, work_loc) &
    !$OMP SHARED(env, unit_out, prt_thresh, q_thresh, Qmax_all, omega, rs_mode, nwritten, &
    !$OMP show_prog, n_est, total_work, done_work, last_pct) NUM_THREADS(nthreads)
    call eri_work_init(work_loc, env%max_L)
    allocate(q_buf((MAX_CART * MAX_CART)**2))
    nbuf = 0

    !$OMP DO SCHEDULE(dynamic, 4)
    do ipair = 1, env%npair
        Qab = env%pairs(ipair)%Q_val
        if (q_thresh > 0.0_dp .and. Qab * Qmax_all < q_thresh) then
            if (show_prog) then
                !$OMP CRITICAL (eri_ao_prog)
                call update_pair_progress(n_est(ipair), total_work, done_work, last_pct)
                !$OMP END CRITICAL (eri_ao_prog)
            end if
            cycle
        end if

        ish = env%pairs(ipair)%ish
        jsh = env%pairs(ipair)%jsh
        i0  = env%shells(ish)%bas_start
        j0  = env%shells(jsh)%bas_start
        nba = env%shells(ish)%nbas
        nbb = env%shells(jsh)%nbas

        do jpair = 1, ipair
            if (q_thresh > 0.0_dp .and. Qab * env%pairs(jpair)%Q_val < q_thresh) exit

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
                            if (ipair == jpair .and. p1 < p2) cycle

                            val = q_buf(idx)
                            if (prt_thresh > 0.0_dp) then
                                if (abs(val) < prt_thresh) cycle
                            end if

                            nbuf = nbuf + 1
                            if (p1 >= p2) then
                                buf_i(nbuf) = mu; buf_j(nbuf) = nu
                                buf_k(nbuf) = la; buf_l(nbuf) = si
                            else
                                buf_i(nbuf) = la; buf_j(nbuf) = si
                                buf_k(nbuf) = mu; buf_l(nbuf) = nu
                            end if
                            buf_v(nbuf) = val

                            if (nbuf == AO_BUF_SZ) then
                                !$OMP CRITICAL (eri_ao_write)
                                do m = 1, nbuf
                                    write(unit_out, "(4i6,2x,ES22.12E3)") &
                                        buf_i(m), buf_j(m), buf_k(m), buf_l(m), buf_v(m)
                                end do
                                nwritten = nwritten + int(nbuf, i8)
                                !$OMP END CRITICAL (eri_ao_write)
                                nbuf = 0
                            end if
                        end do
                    end do
                end do
            end do
        end do

        if (show_prog) then
            !$OMP CRITICAL (eri_ao_prog)
            call update_pair_progress(n_est(ipair), total_work, done_work, last_pct)
            !$OMP END CRITICAL (eri_ao_prog)
        end if
    end do
    !$OMP END DO

    if (nbuf > 0) then
        !$OMP CRITICAL (eri_ao_write)
        do m = 1, nbuf
            write(unit_out, "(4i6,2x,ES22.12E3)") &
                buf_i(m), buf_j(m), buf_k(m), buf_l(m), buf_v(m)
        end do
        nwritten = nwritten + int(nbuf, i8)
        !$OMP END CRITICAL (eri_ao_write)
    end if

    deallocate(q_buf)
    call eri_work_free(work_loc)
    !$OMP END PARALLEL

    if (show_prog .and. last_pct < 100) call showprog(100, 100)
    deallocate(n_est)
end subroutine eri_write_ao_txt

!-------------------------------------------------------------------------------
! [PUBLIC] eri_calc_mo_quartet
! Purpose : Compute a single MO-basis ERI (ij|kl) directly in Chemist's notation
!           from four AO expansion vectors Ci, Cj, Ck, Cl without storing 4D ERIs.
! Usage   : Forms Pkl = Ck*Cl^T, evaluates J[Pkl] via eri_build_JK (is_sym_in=.false.),
!           and contracts sum(Pij * J[Pkl]). Ideal for a few specific MO quartets;
!           for many orbital pairs use eri_calc_mo_JK_pairs or eri_build_incore.
! Args    : env           (in)      - Initialized eri_env_t
!           Ci,Cj,Ck,Cl   (in)      - MO coefficient vectors (1:env%nbasis)
!           val           (out)     - Resulting MO integral (ij|kl) in Hartree
!           thresh_in     (in, opt) - Screening threshold (default: 1.0e-12_dp)
!           omega_in      (in, opt) - Range-separation omega (default: 0.0_dp)
!           rs_mode_in    (in, opt) - RS_FULL (default), RS_LR, or RS_SR
!-------------------------------------------------------------------------------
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
    ! [INTERNAL] Compute outer product A(r,c) = x(r) * y(c)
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

!-------------------------------------------------------------------------------
! [PUBLIC] eri_calc_mo_JK_pairs
! Purpose : Direct OpenMP batched evaluation of all MO-pair Coulomb integrals
!           Jmo(i,j) = (ii|jj) and exchange integrals Kmo(i,j) = (ij|ij) for
!           norb orbitals C(:, 1:norb) in O(N^4 * norb) work via eri_build_JK_batch
!           and BLAS dgemm contraction.
! Usage   : Useful for orbital-pair energy analysis, orb2eint.txt export, and
!           Edmiston-Ruedenberg localization (sum_i Jmo(i,i)). For closed-shell
!           occupied MOs: E_J = 2*sum(Jmo) and E_K = -sum(Kmo).
! Args    : env          (in)      - Initialized eri_env_t
!           C            (in)      - MO coefficient matrix (env%nbasis, norb)
!           norb         (in)      - Number of orbitals in C
!           Jmo, Kmo     (out)     - Symmetric MO J and K matrices (norb, norb)
!           thresh_in    (in, opt) - Screening threshold (default: 1.0e-12_dp)
!           omega_in     (in, opt) - Range-separation omega (default: 0.0_dp)
!           rs_mode_in   (in, opt) - RS_FULL (default), RS_LR, or RS_SR
!           show_prog_in (in, opt) - Show showprog bar (default: .false.)
!-------------------------------------------------------------------------------
subroutine eri_calc_mo_JK_pairs(env, C, norb, Jmo, Kmo, thresh_in, omega_in, rs_mode_in, show_prog_in)
    type(eri_env_t), intent(in) :: env
    integer, intent(in) :: norb
    real(dp), intent(in) :: C(env%nbasis, norb)
    real(dp), intent(out) :: Jmo(norb, norb), Kmo(norb, norb)
    real(dp), intent(in), optional :: thresh_in, omega_in
    integer, intent(in), optional :: rs_mode_in
    logical, intent(in), optional :: show_prog_in

    logical :: show_prog, want_K
    real(dp) :: thresh, omega, cnu
    integer :: rs_mode, nbas, nbatch, ibeg, iend, ncur, m, iorb, jorb, mu, nu, ncol, k
    integer :: p_start, p_end
    integer(i8) :: mem_per_mat, target_mem
    real(dp), allocatable :: P_batch(:,:,:), J_batch(:,:,:), K_batch(:,:,:), tmp_M(:,:)

    show_prog = .false.; if (present(show_prog_in)) show_prog = show_prog_in
    thresh    = 1.0e-12_dp; if (present(thresh_in)) thresh = thresh_in
    omega     = 0.0_dp;     if (present(omega_in)) omega = omega_in
    rs_mode   = RS_FULL;    if (present(rs_mode_in)) rs_mode = rs_mode_in

    nbas = env%nbasis
    Jmo = 0.0_dp
    Kmo = 0.0_dp
    if (.not. env%initialized .or. env%npair == 0 .or. norb <= 0) then
        if (show_prog) call showprog(100, 100)
        return
    end if

    ! Adaptive batch size capped at 64 and ~256 MB total scratch (shared + OpenMP threads)
    mem_per_mat = int(6 + 2 * max(1, nthreads), i8) * int(nbas, i8) * int(nbas, i8) * 8_i8
    target_mem  = 256_i8 * 1024_i8 * 1024_i8
    nbatch = int(max(1_i8, min(int(norb, i8), min(64_i8, target_mem / max(1_i8, mem_per_mat)))))

    allocate(tmp_M(nbas, norb))

    do ibeg = 1, norb, nbatch
        iend = min(norb, ibeg + nbatch - 1)
        ncur = iend - ibeg + 1
        want_K = (ibeg < norb)

        allocate(P_batch(nbas, nbas, ncur), J_batch(nbas, nbas, ncur))
        if (want_K) allocate(K_batch(nbas, nbas, ncur))

        !$OMP PARALLEL DO PRIVATE(m, iorb, nu, mu, cnu) SHARED(P_batch, C, nbas, ibeg, ncur) NUM_THREADS(nthreads)
        do m = 1, ncur
            iorb = ibeg + m - 1
            do nu = 1, nbas
                cnu = C(nu, iorb)
                do mu = 1, nbas
                    P_batch(mu, nu, m) = C(mu, iorb) * cnu
                end do
            end do
        end do
        !$OMP END PARALLEL DO

        p_start = int((int(ibeg - 1, i8) * 100_i8) / int(norb, i8))
        p_end   = int((int(iend, i8) * 100_i8) / int(norb, i8))

        if (want_K) then
            call eri_build_JK_batch(env, ncur, P_batch, J_arr=J_batch, K_arr=K_batch, &
                                    do_J=.true., do_K=.true., thresh_in=thresh, omega_in=omega, &
                                    rs_mode_in=rs_mode, show_prog_in=show_prog, &
                                    prog_range_in=[p_start, p_end])
        else
            call eri_build_JK_batch(env, ncur, P_batch, J_arr=J_batch, &
                                    do_J=.true., do_K=.false., thresh_in=thresh, omega_in=omega, &
                                    rs_mode_in=rs_mode, show_prog_in=show_prog, &
                                    prog_range_in=[p_start, p_end])
        end if

        do m = 1, ncur
            iorb = ibeg + m - 1
            ncol = norb - iorb + 1
            call dgemm('N', 'N', nbas, ncol, nbas, 1.0_dp, J_batch(1, 1, m), nbas, &
                       C(1, iorb), nbas, 0.0_dp, tmp_M(1, 1), nbas)
            do k = 1, ncol
                jorb = iorb + k - 1
                Jmo(iorb, jorb) = dot_product(C(1:nbas, jorb), tmp_M(1:nbas, k))
                Jmo(jorb, iorb) = Jmo(iorb, jorb)
            end do

            Kmo(iorb, iorb) = Jmo(iorb, iorb)
            if (want_K .and. ncol > 1) then
                call dgemm('N', 'N', nbas, ncol - 1, nbas, 1.0_dp, K_batch(1, 1, m), nbas, &
                           C(1, iorb + 1), nbas, 0.0_dp, tmp_M(1, 1), nbas)
                do k = 1, ncol - 1
                    jorb = iorb + k
                    Kmo(iorb, jorb) = dot_product(C(1:nbas, jorb), tmp_M(1:nbas, k))
                    Kmo(jorb, iorb) = Kmo(iorb, jorb)
                end do
            end if
        end do

        deallocate(P_batch, J_batch)
        if (want_K) deallocate(K_batch)
    end do

    deallocate(tmp_M)
end subroutine eri_calc_mo_JK_pairs

!===============================================================================
! 9. Exact 1-Electron Integrals (S, T, V_ne, Scalar ECP) Matching env's Basis
!===============================================================================
!-------------------------------------------------------------------------------
! [INTERNAL] os_overlap_1d
! Purpose : Compute 1D unnormalized Cartesian overlap recurrence table
!           S1d(0:La, 0:Lb) via Obara-Saika VRR with S1d(0,0) = 1.0 (excluding
!           Gaussian prefactor (pi/p)^(1/2)*Kab).
! Usage   : Called by eri_calc_1e_STV up to (La+1, Lb+1) to assemble both
!           overlap S and analytical kinetic energy T integrals.
! Args    : La, Lb (in)  - Max angular momenta along this axis on A and B
!           inv2p  (in)  - 1 / (2*(ea + eb))
!           PA, PB (in)  - 1D displacements P - A and P - B
!           S1d    (out) - 1D overlap table S1d(0:La, 0:Lb)
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [PUBLIC] eri_calc_1e_STV
! Purpose : Evaluate exact one-electron overlap (S_mat), kinetic energy (T_mat),
!           and nuclear-electron attraction (V_mat, negative definite) matrices
!           in env's exact AO basis (contracted Cartesian/spherical or .wfn/.wfx
!           deduplicated primitive basis), with optional per-atom breakdown V_atom.
! Usage   : Parallelized with OpenMP over env%pairs using Obara-Saika 1D overlap
!           for S/T and 1D Rys quadrature + hrr_transfer for V_ne, followed by
!           transform_1e_block. Sums over nuclei a(1:ncenter) skipping ghost Bq
!           atoms (|charge| <= 1e-14); note that ECP 1e pseudopotentials are not
!           included. When V_atom is present, sum(V_atom, dim=3) == V_mat.
! Args    : env    (in)       - Initialized eri_env_t
!           S_mat  (out)      - Symmetric overlap matrix (nbasis, nbasis)
!           T_mat  (out)      - Symmetric kinetic energy matrix (nbasis, nbasis)
!           V_mat  (out)      - Symmetric total V_ne matrix (nbasis, nbasis)
!           V_atom (out, opt) - Atom-resolved V_ne^(A) matrices (nbasis,nbasis,ncenter)
!-------------------------------------------------------------------------------
subroutine eri_calc_1e_STV(env, S_mat, T_mat, V_mat, V_atom)
    type(eri_env_t), intent(in) :: env
    real(dp), intent(out) :: S_mat(env%nbasis, env%nbasis)
    real(dp), intent(out) :: T_mat(env%nbasis, env%nbasis)
    real(dp), intent(out) :: V_mat(env%nbasis, env%nbasis)
    real(dp), intent(out), optional :: V_atom(env%nbasis, env%nbasis, ncenter)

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
    real(dp), allocatable :: V_e0_at(:,:)
    logical :: do_atom

    nbas = env%nbasis
    do_atom = present(V_atom)
    S_mat = 0.0_dp
    T_mat = 0.0_dp
    V_mat = 0.0_dp
    if (do_atom) V_atom = 0.0_dp
    if (.not. env%initialized) return

    !$OMP PARALLEL PRIVATE(ipair, ish, jsh, La, Lb, Lab, nca, ncb, nba, nbb, &
    !$OMP ip, jp, icen, nrys, r, le, ie, idx_e, ia, ib, mu, nu, i0, j0, nce, &
    !$OMP ax, ay, az, bx, by, bz, ex, ey, ez, e_lx, e_ly, e_lz, &
    !$OMP p, inv2p, ea, eb, AB, AB2, mu_ab, Kab, Pxyz, PA, PB, PC, pref_ovl, pref_nuc, &
    !$OMP T_c, Zc, u, w, Sx, Sy, Sz, Tx, Ty, Tz, val, c00x, c00y, c00z, b10, &
    !$OMP Vx, Vy, Vz, S_car, T_car, V_e0, V_e0_at, V_car, S_act, T_act, V_act, tmp_m, h0, h1) &
    !$OMP SHARED(env, S_mat, T_mat, V_mat, V_atom, do_atom, a, ncenter) NUM_THREADS(nthreads)
    if (do_atom) allocate(V_e0_at(300, ncenter))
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
        if (do_atom) V_e0_at(1:nce, 1:ncenter) = 0.0_dp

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
                        if (do_atom) V_e0_at(idx_e, icen) = V_e0_at(idx_e, icen) + val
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
        if (do_atom) then
            do icen = 1, ncenter
                if (abs(a(icen)%charge) <= 1.0e-14_dp) cycle
                call hrr_transfer(1, La, Lb, AB, V_e0_at(1:nce, icen), 1, h0, h1, V_car(1:nca, 1:ncb), 1)
                call transform_1e_block(env%shells(ish), env%shells(jsh), V_car(1:nca, 1:ncb), V_act(1:nba, 1:nbb), tmp_m)
                do ib = 1, nbb
                    nu = j0 + ib - 1
                    do ia = 1, nba
                        mu = i0 + ia - 1
                        V_atom(mu, nu, icen) = V_act(ia, ib)
                        V_atom(nu, mu, icen) = V_act(ia, ib)
                    end do
                end do
            end do
        end if
    end do
    !$OMP END DO
    if (do_atom) deallocate(V_e0_at)
    !$OMP END PARALLEL
end subroutine eri_calc_1e_STV

!-------------------------------------------------------------------------------
! [PUBLIC] eri_calc_1e_SAP
! Purpose : Evaluate exact analytical one-electron Superposition of Atomic
!           Potentials (SAP) matrix elements in env's AO basis for a general
!           sum of atom-centered erfc-screened Coulomb potentials:
!             V_SAP(r) = sum_{C=1}^{natm_c} sum_{k=1}^{nterm_c(C)}
!                        coefs_c(k,C) * erfc(sqrt(exps_c(k,C)) * |r - R_C|) / |r - R_C|
!           In Lehtola's sap_grasp_large convention (J. Chem. Phys. 152, 144105,
!           2020), sum_k coefs_c(k,C) = -Z_C (attractive), so V_SAP(r) = -Z_eff(r)/r
!           already incorporates both nuclear attraction and electronic screening.
! Usage   : Parallelized with OpenMP over env%pairs using exact 1D Rys quadrature
!           for 1/r and range-separated erf(sqrt(alpha)*r)/r (with scaled roots
!           u_eff = theta * u, weights w_eff = sqrt(theta) * w, T_eff = theta * T,
!           theta = alpha / (p + alpha)), followed by hrr_transfer and
!           transform_1e_block. Terms with theta * T > 50.0 (error < 1e-22) are
!           rigorously screened out together with their matching 1/r weight.
!           If exps_c(k,C) <= 0, the term is treated as pure unscreened c_k / r.
! Args    : env      (in)  - Initialized eri_env_t
!           natm_c   (in)  - Number of potential centers
!           xyz_c    (in)  - Center coordinates (3, natm_c) in Bohr
!           nterm_c  (in)  - Number of erfc terms per center (natm_c)
!           max_term (in)  - Leading dimension of exps_c and coefs_c
!           exps_c   (in)  - Gaussian exponents alpha_k (max_term, natm_c)
!           coefs_c  (in)  - Expansion coefficients c_k (max_term, natm_c)
!           V_sap    (out) - Symmetric SAP potential matrix (env%nbasis, env%nbasis)
!-------------------------------------------------------------------------------
subroutine eri_calc_1e_SAP(env, natm_c, xyz_c, nterm_c, max_term, exps_c, coefs_c, V_sap)
    type(eri_env_t), intent(in) :: env
    integer, intent(in) :: natm_c, max_term
    real(dp), intent(in) :: xyz_c(3, natm_c)
    integer, intent(in) :: nterm_c(natm_c)
    real(dp), intent(in) :: exps_c(max_term, natm_c), coefs_c(max_term, natm_c)
    real(dp), intent(out) :: V_sap(env%nbasis, env%nbasis)

    real(dp), parameter :: SAP_T_CUT = 50.0_dp
    integer :: ipair, ish, jsh, La, Lb, Lab, nca, ncb, nba, nbb, nbas
    integer :: ip, jp, ic, k, nrys, r, le, ie, idx_e, ia, ib, mu, nu, i0, j0, nce
    integer :: nact, ia_k
    integer :: e_lx(300), e_ly(300), e_lz(300)
    integer, allocatable :: act_k(:)
    real(dp), allocatable :: alpha_min(:)
    real(dp) :: p, inv2p, ea, eb, AB(3), AB2, mu_ab, Kab, Pxyz(3), PA(3), PC(3), pc2
    real(dp) :: val, pref_base, T_c, alpha, theta, T_eff, sq_th, w_nuc, ck, c00x, c00y, c00z, b10, u_eff
    real(dp) :: u(MAX_RYS), w(MAX_RYS), F0(0:0)
    real(dp) :: Vx(MAX_RYS, 0:2*MAX_L), Vy(MAX_RYS, 0:2*MAX_L), Vz(MAX_RYS, 0:2*MAX_L)
    real(dp) :: V_e0(300), V_car(MAX_CART, MAX_CART), V_act(MAX_CART, MAX_CART)
    real(dp) :: tmp_m(MAX_CART, MAX_CART), h0(1, 900), h1(1, 900)

    nbas = env%nbasis
    V_sap = 0.0_dp
    if (.not. env%initialized .or. natm_c <= 0 .or. max_term <= 0) return

    call ensure_math_init(env%max_L)

    ! Precompute minimum positive exponent per center for fast outer distance screening
    allocate(alpha_min(natm_c))
    do ic = 1, natm_c
        if (nterm_c(ic) <= 0) then
            alpha_min(ic) = -1.0_dp
        else
            alpha_min(ic) = minval(exps_c(1:nterm_c(ic), ic))
        end if
    end do

    !$OMP PARALLEL PRIVATE(ipair, ish, jsh, La, Lb, Lab, nca, ncb, nba, nbb, &
    !$OMP ip, jp, ic, k, nrys, r, le, ie, idx_e, ia, ib, mu, nu, i0, j0, nce, &
    !$OMP nact, ia_k, act_k, e_lx, e_ly, e_lz, p, inv2p, ea, eb, AB, AB2, mu_ab, Kab, &
    !$OMP Pxyz, PA, PC, pc2, val, pref_base, T_c, alpha, theta, T_eff, sq_th, w_nuc, ck, &
    !$OMP c00x, c00y, c00z, b10, u_eff, u, w, F0, Vx, Vy, Vz, V_e0, V_car, V_act, tmp_m, h0, h1) &
    !$OMP SHARED(env, natm_c, xyz_c, nterm_c, max_term, exps_c, coefs_c, alpha_min, V_sap) NUM_THREADS(nthreads)
    allocate(act_k(max_term))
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

        V_e0(1:nce) = 0.0_dp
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
                Pxyz  = (ea * env%shells(ish)%coord + eb * env%shells(jsh)%coord) / p
                PA    = Pxyz - env%shells(ish)%coord
                pref_base = val * (2.0_dp * PI_DP / p)

                do ic = 1, natm_c
                    if (nterm_c(ic) <= 0) cycle
                    PC  = Pxyz - xyz_c(:, ic)
                    pc2 = dot_product(PC, PC)
                    T_c = p * pc2

                    ! Quick whole-center skip if even the most diffuse erfc vanishes (< 1e-22)
                    if (alpha_min(ic) > 0.0_dp) then
                        if ((alpha_min(ic) / (p + alpha_min(ic))) * T_c > SAP_T_CUT) cycle
                    end if

                    ! Gather active terms with theta * T_c <= SAP_T_CUT and matching 1/r weight
                    w_nuc = 0.0_dp
                    nact  = 0
                    do k = 1, nterm_c(ic)
                        ck = coefs_c(k, ic)
                        if (abs(ck) <= 1.0e-30_dp) cycle
                        alpha = exps_c(k, ic)
                        if (alpha <= 0.0_dp) then
                            w_nuc = w_nuc + ck
                        else
                            theta = alpha / (p + alpha)
                            if (theta * T_c > SAP_T_CUT) cycle
                            w_nuc = w_nuc + ck
                            nact = nact + 1
                            act_k(nact) = k
                        end if
                    end do

                    if (nact == 0 .and. abs(w_nuc) <= 1.0e-30_dp) cycle

                    ! Fast path for Lab == 0 (ss shell pair)
                    if (Lab == 0) then
                        val = 0.0_dp
                        if (abs(w_nuc) > 1.0e-30_dp) then
                            call eri_boys_eval(0, T_c, F0)
                            val = val + w_nuc * F0(0)
                        end if
                        do ia_k = 1, nact
                            k = act_k(ia_k)
                            alpha = exps_c(k, ic)
                            theta = alpha / (p + alpha)
                            call eri_boys_eval(0, theta * T_c, F0)
                            val = val - coefs_c(k, ic) * sqrt(theta) * F0(0)
                        end do
                        V_e0(1) = V_e0(1) + pref_base * val
                        cycle
                    end if

                    ! 1. Standard 1/r term with combined active weight w_nuc
                    if (abs(w_nuc) > 1.0e-30_dp) then
                        call eri_rys_roots_weights(nrys, T_c, u(1:nrys), w(1:nrys))
                        Vx(1:nrys, 0) = 1.0_dp
                        Vy(1:nrys, 0) = 1.0_dp
                        Vz(1:nrys, 0) = (pref_base * w_nuc) * w(1:nrys)
                        do r = 1, nrys
                            Vx(r, 1) = PA(1) - u(r) * PC(1)
                            Vy(r, 1) = PA(2) - u(r) * PC(2)
                            Vz(r, 1) = (PA(3) - u(r) * PC(3)) * Vz(r, 0)
                        end do
                        do le = 1, Lab - 1
                            do r = 1, nrys
                                b10  = inv2p * (1.0_dp - u(r))
                                c00x = PA(1) - u(r) * PC(1)
                                c00y = PA(2) - u(r) * PC(2)
                                c00z = PA(3) - u(r) * PC(3)
                                Vx(r, le + 1) = c00x * Vx(r, le) + real(le, dp) * b10 * Vx(r, le - 1)
                                Vy(r, le + 1) = c00y * Vy(r, le) + real(le, dp) * b10 * Vy(r, le - 1)
                                Vz(r, le + 1) = c00z * Vz(r, le) + real(le, dp) * b10 * Vz(r, le - 1)
                            end do
                        end do
                        do idx_e = 1, nce
                            val = 0.0_dp
                            do r = 1, nrys
                                val = val + Vx(r, e_lx(idx_e)) * Vy(r, e_ly(idx_e)) * Vz(r, e_lz(idx_e))
                            end do
                            V_e0(idx_e) = V_e0(idx_e) + val
                        end do
                    end if

                    ! 2. Subtract range-separated erf(sqrt(alpha_k)*r)/r screening terms
                    do ia_k = 1, nact
                        k     = act_k(ia_k)
                        ck    = coefs_c(k, ic)
                        alpha = exps_c(k, ic)
                        theta = alpha / (p + alpha)
                        sq_th = sqrt(theta)
                        T_eff = theta * T_c
                        call eri_rys_roots_weights(nrys, T_eff, u(1:nrys), w(1:nrys))
                        Vx(1:nrys, 0) = 1.0_dp
                        Vy(1:nrys, 0) = 1.0_dp
                        Vz(1:nrys, 0) = (-pref_base * ck * sq_th) * w(1:nrys)
                        do r = 1, nrys
                            u_eff    = theta * u(r)
                            Vx(r, 1) = PA(1) - u_eff * PC(1)
                            Vy(r, 1) = PA(2) - u_eff * PC(2)
                            Vz(r, 1) = (PA(3) - u_eff * PC(3)) * Vz(r, 0)
                        end do
                        do le = 1, Lab - 1
                            do r = 1, nrys
                                u_eff = theta * u(r)
                                b10   = inv2p * (1.0_dp - u_eff)
                                c00x  = PA(1) - u_eff * PC(1)
                                c00y  = PA(2) - u_eff * PC(2)
                                c00z  = PA(3) - u_eff * PC(3)
                                Vx(r, le + 1) = c00x * Vx(r, le) + real(le, dp) * b10 * Vx(r, le - 1)
                                Vy(r, le + 1) = c00y * Vy(r, le) + real(le, dp) * b10 * Vy(r, le - 1)
                                Vz(r, le + 1) = c00z * Vz(r, le) + real(le, dp) * b10 * Vz(r, le - 1)
                            end do
                        end do
                        do idx_e = 1, nce
                            val = 0.0_dp
                            do r = 1, nrys
                                val = val + Vx(r, e_lx(idx_e)) * Vy(r, e_ly(idx_e)) * Vz(r, e_lz(idx_e))
                            end do
                            V_e0(idx_e) = V_e0(idx_e) + val
                        end do
                    end do
                end do
            end do
        end do

        call hrr_transfer(1, La, Lb, AB, V_e0(1:nce), 1, h0, h1, V_car(1:nca, 1:ncb), 1)
        call transform_1e_block(env%shells(ish), env%shells(jsh), V_car(1:nca, 1:ncb), V_act(1:nba, 1:nbb), tmp_m)

        i0 = env%shells(ish)%bas_start
        j0 = env%shells(jsh)%bas_start
        do ib = 1, nbb
            nu = j0 + ib - 1
            do ia = 1, nba
                mu = i0 + ia - 1
                V_sap(mu, nu) = V_act(ia, ib)
                V_sap(nu, mu) = V_act(ia, ib)
            end do
        end do
    end do
    !$OMP END DO
    deallocate(act_k)
    !$OMP END PARALLEL
    deallocate(alpha_min)
end subroutine eri_calc_1e_SAP

!-------------------------------------------------------------------------------
! [INTERNAL] transform_1e_block
! Purpose : Transform a shell-pair 1e integral block from canonical Cartesian
!           basis Mcar(ncar_a, ncar_b) into Multiwfn AO basis Mact(nbas_a, nbas_b)
!           via Tmat_a^T * Mcar * Tmat_b using BLAS dgemm.
! Usage   : Called by eri_calc_1e_STV for S, T, V_ne, and V_atom shell blocks.
! Args    : sha, shb (in)    - Bra and ket shell descriptors
!           Mcar     (in)    - Canonical Cartesian block (sha%ncar, shb%ncar)
!           Mact     (out)   - Transformed AO block (sha%nbas, shb%nbas)
!           tmp      (inout) - Scratch matrix (MAX_CART, MAX_CART)
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [PUBLIC] eri_ecp_free
! Purpose : Deallocate all allocatable arrays inside an ecp_atom_t(:) array
!           and reset scalar metadata fields.
! Usage   : Call after finishing ECP integral calculations to release memory.
! Args    : ecp_atoms (inout) - Array of ecp_atom_t descriptors to clear
!-------------------------------------------------------------------------------
subroutine eri_ecp_free(ecp_atoms)
    type(ecp_atom_t), intent(inout) :: ecp_atoms(:)
    integer :: i
    do i = 1, size(ecp_atoms)
        if (allocated(ecp_atoms(i)%l_chan)) deallocate(ecp_atoms(i)%l_chan)
        if (allocated(ecp_atoms(i)%n_pow))  deallocate(ecp_atoms(i)%n_pow)
        if (allocated(ecp_atoms(i)%exps))   deallocate(ecp_atoms(i)%exps)
        if (allocated(ecp_atoms(i)%coeffs)) deallocate(ecp_atoms(i)%coeffs)
        ecp_atoms(i)%center = 0; ecp_atoms(i)%ncore = 0
        ecp_atoms(i)%nterm  = 0; ecp_atoms(i)%coord = 0.0_dp
    end do
end subroutine eri_ecp_free

!-------------------------------------------------------------------------------
! [INTERNAL] eval_real_sph_harm
! Purpose : Evaluate orthonormal real spherical harmonics S_{l,m}(u) for
!           l = 0..lmax, m = -l..l at unit vector u(1:3) without polar
!           singularities or factorial overflow.
! Usage   : Packed index is lm = l*l + l + m + 1 (1..(lmax+1)**2). Uses the
!           regular solid-harmonic recurrence (x + i*y)^m on |u| = 1.
! Args    : lmax (in)  - Maximum angular momentum (0 <= lmax <= ECP_LMAX_Y)
!           u    (in)  - Unit Cartesian direction vector u(1:3)
!           Y    (out) - Real spherical harmonics Y(1:(lmax+1)**2)
!-------------------------------------------------------------------------------
subroutine eval_real_sph_harm(lmax, u, Y)
    integer, intent(in) :: lmax
    real(dp), intent(in) :: u(3)
    real(dp), intent(out) :: Y((lmax + 1)**2)
    integer :: l, m
    real(dp) :: x, yv, z, p0, p1, p2, pmm, cm, sm, cm_new, c1, c2

    x = u(1); yv = u(2); z = u(3)
    p0 = 1.0_dp / sqrt(4.0_dp * PI_DP)
    Y(1) = p0
    if (lmax == 0) return
    p1 = sqrt(3.0_dp) * z * p0
    Y(3) = p1
    do l = 2, lmax
        c1 = sqrt(real(4 * l * l - 1, dp) / real(l * l, dp))
        c2 = sqrt(real((2 * l + 1) * (l - 1)**2, dp) / real((2 * l - 3) * l * l, dp))
        p2 = c1 * z * p1 - c2 * p0
        Y(l * l + l + 1) = p2
        p0 = p1; p1 = p2
    end do

    cm = 1.0_dp; sm = 0.0_dp; pmm = sqrt(3.0_dp / (4.0_dp * PI_DP))
    do m = 1, lmax
        cm_new = x * cm - yv * sm; sm = yv * cm + x * sm; cm = cm_new
        if (m >= 2) pmm = pmm * sqrt(real(2 * m + 1, dp) / real(2 * m, dp))
        p0 = pmm
        Y(m * m + 2 * m + 1) = p0 * cm; Y(m * m + 1) = p0 * sm
        if (m + 1 <= lmax) then
            p1 = sqrt(real(2 * m + 3, dp)) * z * p0
            l = m + 1
            Y(l * l + l + m + 1) = p1 * cm; Y(l * l + l - m + 1) = p1 * sm
            do l = m + 2, lmax
                c1 = sqrt(real(4 * l * l - 1, dp) / real(l * l - m * m, dp))
                c2 = sqrt(real((2 * l + 1) * ((l - 1)**2 - m * m), dp) / &
                          real((2 * l - 3) * (l * l - m * m), dp))
                p2 = c1 * z * p1 - c2 * p0
                Y(l * l + l + m + 1) = p2 * cm; Y(l * l + l - m + 1) = p2 * sm
                p0 = p1; p1 = p2
            end do
        end if
    end do
end subroutine eval_real_sph_harm

!-------------------------------------------------------------------------------
! [INTERNAL] ensure_ecp_init
! Purpose : Thread-safe one-time initialization of ECP angular and radial
!           quadrature tables using Multiwfn's Lebedevgen (194-point grid,
!           algebraic degree 23 >= 2*(MAX_L + MAX_ECP_L) = 20) and gl32_x/w.
! Usage   : Called automatically at entry to eri_calc_1e_ECP; guarded by
!           !$OMP CRITICAL (eri_ecp_init_lock). Populates ecp_leb_*, ecp_leb_S,
!           ecp_ang1, ecp_gl_x/w, ecp_binom, and degree-ordered ecp_mono_*.
! Args    : None
!-------------------------------------------------------------------------------
subroutine ensure_ecp_init()
    integer :: g, n, ix, iy, iz, im, l, m, lm
    real(dp) :: u(3), mono, xp(0:2*MAX_L), yp(0:2*MAX_L), zp(0:2*MAX_L)

    if (.not. math_inited) call ensure_math_init(0)
    !$OMP CRITICAL (eri_ecp_init_lock)
    if (.not. ecp_inited) then
        do g = 1, GL_NPAN
            ecp_gl_x(g) = real(gl32_x(g), dp); ecp_gl_w(g) = real(gl32_w(g), dp)
        end do
        ecp_binom = 0.0_dp
        do n = 0, 2 * MAX_L
            ecp_binom(n, 0) = 1.0_dp; ecp_binom(n, n) = 1.0_dp
            do ix = 1, n - 1
                ecp_binom(n, ix) = ecp_binom(n - 1, ix - 1) + ecp_binom(n - 1, ix)
            end do
        end do
        ecp_mono_idx = 0; im = 0
        do n = 0, 2 * MAX_L
            ecp_mono_off(n) = im + 1
            do ix = n, 0, -1
                do iy = n - ix, 0, -1
                    iz = n - ix - iy; im = im + 1
                    ecp_mono_idx(ix, iy, iz) = im
                    ecp_mono_lx(im) = ix; ecp_mono_ly(im) = iy; ecp_mono_lz(im) = iz
                end do
            end do
        end do
        ecp_mono_off(2 * MAX_L + 1) = im + 1

        call Lebedevgen(ECP_LEB_NPTS, ecp_leb_x, ecp_leb_y, ecp_leb_z, ecp_leb_w)
        ecp_leb_w = (4.0_dp * PI_DP) * ecp_leb_w
        ecp_ang1 = 0.0_dp
        do g = 1, ECP_LEB_NPTS
            u = [ ecp_leb_x(g), ecp_leb_y(g), ecp_leb_z(g) ]
            call eval_real_sph_harm(ECP_LMAX_Y, u, ecp_leb_S(:, g))
            xp(0) = 1.0_dp; yp(0) = 1.0_dp; zp(0) = 1.0_dp
            do n = 1, 2 * MAX_L
                xp(n) = xp(n - 1) * u(1); yp(n) = yp(n - 1) * u(2); zp(n) = zp(n - 1) * u(3)
            end do
            do im = 1, ECP_NMON
                mono = ecp_leb_w(g) * xp(ecp_mono_lx(im)) * yp(ecp_mono_ly(im)) * zp(ecp_mono_lz(im))
                n = ecp_mono_lx(im) + ecp_mono_ly(im) + ecp_mono_lz(im)
                do l = mod(n, 2), n, 2
                    do m = -l, l
                        lm = l * l + l + m + 1
                        ecp_ang1(lm, im) = ecp_ang1(lm, im) + mono * ecp_leb_S(lm, g)
                    end do
                end do
            end do
        end do
        ecp_inited = .true.
    end if
    !$OMP END CRITICAL (eri_ecp_init_lock)
end subroutine ensure_ecp_init

!-------------------------------------------------------------------------------
! [INTERNAL] eval_bessel_M
! Purpose : Evaluate exponentially scaled modified spherical Bessel functions
!           M_l(z) = exp(-z) * i_l(z) for l = 0..lmax and all z >= 0 to near-
!           machine precision (~1e-15) without overflow or cancellation.
! Usage   : Power series for z <= 2; Miller downward recursion normalized by
!           exact M_0(z) = (1 - exp(-2z))/(2z) for 2 < z <= 60; exact finite
!           1/(2z) polynomial for z > 60 (exp(-2z) < 1e-52).
! Args    : lmax (in)  - Maximum Bessel order (0 <= lmax <= ECP_LMAX_Y)
!           z    (in)  - Non-negative Bessel argument
!           M    (out) - Scaled Bessel values M(0:lmax)
!-------------------------------------------------------------------------------
subroutine eval_bessel_M(lmax, z, M)
    integer, intent(in) :: lmax
    real(dp), intent(in) :: z
    real(dp), intent(out) :: M(0:lmax)
    integer :: l, k, l_start
    real(dp) :: z2h, pref, term, sumv, invz, inv2z, m_next, m_curr, m_prev, scl

    if (z < 1.0e-15_dp) then
        M(0) = 1.0_dp; if (lmax >= 1) M(1:lmax) = 0.0_dp; return
    end if
    if (lmax == 0) then
        if (z > 60.0_dp) then; M(0) = 0.5_dp / z
        else; M(0) = (1.0_dp - exp(-2.0_dp * z)) / (2.0_dp * z)
        end if
        return
    end if
    if (z <= 2.0_dp) then
        z2h = 0.5_dp * z * z; pref = exp(-z)
        do l = 0, lmax
            if (l > 0) pref = pref * z / real(2 * l + 1, dp)
            term = 1.0_dp; sumv = 1.0_dp
            do k = 1, 30
                term = term * z2h / real(k * (2 * l + 2 * k + 1), dp)
                sumv = sumv + term
                if (term <= 1.0e-16_dp * sumv) exit
            end do
            M(l) = pref * sumv
        end do
    else if (z <= 60.0_dp) then
        invz = 1.0_dp / z; l_start = lmax + int(1.6_dp * z) + 30
        m_next = 0.0_dp; m_curr = 1.0e-200_dp
        do l = l_start, 1, -1
            m_prev = m_next + real(2 * l + 1, dp) * invz * m_curr
            if (m_prev > 1.0e100_dp) then
                m_prev = m_prev * 1.0e-150_dp; m_curr = m_curr * 1.0e-150_dp
                m_next = m_next * 1.0e-150_dp
                if (l < lmax) M(l + 1:lmax) = M(l + 1:lmax) * 1.0e-150_dp
            end if
            if (l <= lmax) M(l) = m_curr
            if (l == 1)    M(0) = m_prev
            m_next = m_curr; m_curr = m_prev
        end do
        scl = ((1.0_dp - exp(-2.0_dp * z)) * 0.5_dp * invz) / M(0)
        M(0:lmax) = M(0:lmax) * scl
    else
        inv2z = 0.5_dp / z
        do l = 0, lmax
            term = 1.0_dp; sumv = 1.0_dp
            do k = 1, l
                term = -term * real((l + k) * (l - k + 1), dp) * inv2z / real(k, dp)
                sumv = sumv + term
            end do
            M(l) = inv2z * sumv
        end do
    end if
end subroutine eval_bessel_M

!-------------------------------------------------------------------------------
! [INTERNAL] ecp_radial_int
! Purpose : Unified Type-1 and Type-2 ECP radial quadrature evaluator:
!             R(N, l1, l2) = int_0^inf r^(N+n_pow) exp(-gamma*(r-r0)^2) *
!                            M_{l1}(k1*r) * M_{l2}(k2*r) dr
!           for N = 0..Nmax, l1 = 0..lam1_max, l2 = 0..lam2_max.
! Usage   : Pass lam2_max = 0, k2 = 0.0_dp for Type-1 local integrals (M2(0)=1
!           with zero extra Bessel calls). Integrates on [max(0,r0-delta), r0+delta]
!           via 48-pt Gauss-Legendre (auto-splits near r = 0 if max(k1,k2)*r_max > 16).
! Args    : Nmax, lam1_max, lam2_max, n_pow (in)  - Index bounds & r-power
!           gamma, r0, k1, k2               (in)  - Exponent, peak, Bessel args
!           R                               (out) - Radial table (0:Nmax,0:l1,0:l2)
!-------------------------------------------------------------------------------
subroutine ecp_radial_int(Nmax, lam1_max, lam2_max, n_pow, gamma, r0, k1, k2, R)
    integer, intent(in) :: Nmax, lam1_max, lam2_max, n_pow
    real(dp), intent(in) :: gamma, r0, k1, k2
    real(dp), intent(out) :: R(0:Nmax, 0:lam1_max, 0:lam2_max)
    integer :: npan, ipan, iq, n, l1, l2, l1_eff, l2_eff
    real(dp) :: delta, r_min, r_max, r_mid, kmax, pan_a(2), pan_b(2), dr, rq, g_env, m12
    real(dp) :: rpow(0:2*MAX_L), M1(0:ECP_LMAX_Y), M2(0:ECP_LMAX_Y)

    R = 0.0_dp
    l1_eff = lam1_max; if (k1 <= 1.0e-15_dp) l1_eff = 0
    l2_eff = lam2_max; if (k2 <= 1.0e-15_dp) l2_eff = 0

    delta = sqrt((45.0_dp + 2.0_dp * real(Nmax + n_pow, dp)) / gamma)
    r_min = max(0.0_dp, r0 - delta); r_max = r0 + delta
    kmax  = max(k1, k2)
    if (r_min == 0.0_dp .and. kmax * r_max > 16.0_dp) then
        r_mid = min(0.5_dp * r_max, 12.0_dp / kmax)
        npan = 2; pan_a = [0.0_dp, r_mid]; pan_b = [r_mid, r_max]
    else
        npan = 1; pan_a(1) = r_min; pan_b(1) = r_max
    end if

    do ipan = 1, npan
        dr = pan_b(ipan) - pan_a(ipan)
        do iq = 1, GL_NPAN
            rq = pan_a(ipan) + dr * ecp_gl_x(iq)
            g_env = dr * ecp_gl_w(iq) * exp(-gamma * (rq - r0)**2)
            if (g_env <= 1.0e-300_dp) cycle
            if (n_pow == 0) then;      rpow(0) = g_env
            else if (n_pow == 1) then; rpow(0) = g_env * rq
            else if (n_pow == 2) then; rpow(0) = g_env * rq * rq
            else;                      rpow(0) = g_env * (rq**n_pow)
            end if
            do n = 1, Nmax; rpow(n) = rpow(n - 1) * rq; end do

            if (k1 > 1.0e-15_dp) then; call eval_bessel_M(l1_eff, k1 * rq, M1(0:l1_eff))
            else; M1(0) = 1.0_dp
            end if
            if (k2 > 1.0e-15_dp) then; call eval_bessel_M(l2_eff, k2 * rq, M2(0:l2_eff))
            else; M2(0) = 1.0_dp
            end if
            do l2 = 0, l2_eff
                if (M2(l2) == 0.0_dp) cycle
                do l1 = 0, l1_eff
                    m12 = M1(l1) * M2(l2)
                    if (m12 /= 0.0_dp) R(0:Nmax, l1, l2) = R(0:Nmax, l1, l2) + rpow(0:Nmax) * m12
                end do
            end do
        end do
    end do
end subroutine ecp_radial_int

!-------------------------------------------------------------------------------
! [INTERNAL] ecp_shift_conv1d
! Purpose : Precompute 1D shifted-product polynomial coefficients conv(k, a, b)
!           for (x + sA)^a * (x + sB)^b = sum_{k=0}^{a+b} conv(k, a, b) * x^k.
! Usage   : Called once per axis inside eri_calc_1e_ECP Type-1 local channel.
! Args    : La, Lb (in)  - Max angular momenta along this axis on shells A, B
!           sA, sB (in)  - Shifts C_d - A_d and C_d - B_d
!           conv   (out) - Expansion coefficients conv(0:La+Lb, 0:La, 0:Lb)
!-------------------------------------------------------------------------------
subroutine ecp_shift_conv1d(La, Lb, sA, sB, conv)
    integer, intent(in) :: La, Lb
    real(dp), intent(in) :: sA, sB
    real(dp), intent(out) :: conv(0:La+Lb, 0:La, 0:Lb)
    integer :: a, b, i, j
    real(dp) :: pA(0:MAX_L), pB(0:MAX_L)

    pA(0) = 1.0_dp; do a = 1, La; pA(a) = pA(a - 1) * sA; end do
    pB(0) = 1.0_dp; do b = 1, Lb; pB(b) = pB(b - 1) * sB; end do
    conv = 0.0_dp
    do b = 0, Lb
        do a = 0, La
            do j = 0, b
                do i = 0, a
                    conv(i + j, a, b) = conv(i + j, a, b) + &
                        ecp_binom(a, i) * pA(a - i) * ecp_binom(b, j) * pB(b - j)
                end do
            end do
        end do
    end do
end subroutine ecp_shift_conv1d

!-------------------------------------------------------------------------------
! [INTERNAL] ecp_build_shell_ang2
! Purpose : Precompute exact Type-2 angular projection tensor ang2(ia,p,lam,lm)
!           for one active shell (L = La, A_C = A - C) across active projector
!           channels l = 0..l_proj_max:
!             ang2 = (2*lam+1) * int dOmega h_{ia,p}(r) S_{lm}(r) P_lam(uA . r)
! Usage   : Evaluated once per active (shell, ECP center) pair outside primitive
!           and shell-pair loops. Uses O(1) lookup from ecp_ang1 when A_C = 0,
!           and exact Lebedev-194 quadrature + Legendre recurrence when A_C /= 0.
!           Selection rule: max(0, l - p) <= lam <= l + p with l + p + lam even
!           (since degree-p monomials contain angular harmonics q = p, p-2, ...).
! Args    : La, l_proj_max (in)  - Shell L and max active ECP projector L
!           has_l          (in)  - Logical mask(0:l_proj_max) of active channels
!           A_C            (in)  - Displacement vector R_shell - R_ECP (Bohr)
!           ang2           (out) - Allocated tensor (ncar, 0:La, 0:lam_max, ny_p)
!-------------------------------------------------------------------------------
subroutine ecp_build_shell_ang2(La, l_proj_max, has_l, A_C, ang2)
    integer, intent(in) :: La, l_proj_max
    logical, intent(in) :: has_l(0:l_proj_max)
    real(dp), intent(in) :: A_C(3)
    real(dp), allocatable, intent(out) :: ang2(:,:,:,:)
    integer :: ncar, lam_max, ny_p, ia, ax, ay, az, ix, iy, iz, p, l, m, lm, lam, im
    real(dp) :: A_dist, uA(3), CA(3), ct(ECP_LEB_NPTS), wp(ECP_LEB_NPTS)
    real(dp) :: Plam(ECP_LEB_NPTS, 0:ECP_LMAX_Y)
    real(dp) :: pow_c(0:MAX_L, 3), pow_r(ECP_LEB_NPTS, 0:MAX_L, 3)
    real(dp) :: px(ECP_LEB_NPTS, 0:MAX_L, 0:MAX_L), py(ECP_LEB_NPTS, 0:MAX_L, 0:MAX_L)
    real(dp) :: pz(ECP_LEB_NPTS, 0:MAX_L, 0:MAX_L), h_poly(ECP_LEB_NPTS, 0:MAX_L, MAX_CART)

    ncar = ncart_of_L(La); ny_p = (l_proj_max + 1)**2
    A_dist = sqrt(dot_product(A_C, A_C))
    lam_max = merge(0, La + l_proj_max, A_dist <= 1.0e-14_dp)
    allocate(ang2(ncar, 0:La, 0:lam_max, ny_p))
    ang2 = 0.0_dp

    if (A_dist <= 1.0e-14_dp) then
        do ia = 1, ncar
            im = ecp_mono_idx(cart_lx(ia, La), cart_ly(ia, La), cart_lz(ia, La))
            do l = 0, min(l_proj_max, La)
                if (.not. has_l(l) .or. mod(La - l, 2) /= 0) cycle
                do m = -l, l
                    lm = l * l + l + m + 1
                    ang2(ia, La, 0, lm) = ecp_ang1(lm, im)
                end do
            end do
        end do
        return
    end if

    uA = A_C / A_dist; CA = -A_C
    ct = uA(1) * ecp_leb_x + uA(2) * ecp_leb_y + uA(3) * ecp_leb_z
    Plam(:, 0) = 1.0_dp; if (lam_max >= 1) Plam(:, 1) = ct
    do lam = 1, lam_max - 1
        Plam(:, lam + 1) = (real(2 * lam + 1, dp) * ct * Plam(:, lam) - &
                            real(lam, dp) * Plam(:, lam - 1)) / real(lam + 1, dp)
    end do

    pow_c(0, :) = 1.0_dp; pow_r(:, 0, :) = 1.0_dp
    do p = 1, La
        pow_c(p, :)    = pow_c(p - 1, :) * CA
        pow_r(:, p, 1) = pow_r(:, p - 1, 1) * ecp_leb_x
        pow_r(:, p, 2) = pow_r(:, p - 1, 2) * ecp_leb_y
        pow_r(:, p, 3) = pow_r(:, p - 1, 3) * ecp_leb_z
    end do
    do ax = 0, La
        do ix = 0, ax
            px(:, ix, ax) = (ecp_binom(ax, ix) * pow_c(ax - ix, 1)) * pow_r(:, ix, 1)
            py(:, ix, ax) = (ecp_binom(ax, ix) * pow_c(ax - ix, 2)) * pow_r(:, ix, 2)
            pz(:, ix, ax) = (ecp_binom(ax, ix) * pow_c(ax - ix, 3)) * pow_r(:, ix, 3)
        end do
    end do

    h_poly(:, 0:La, 1:ncar) = 0.0_dp
    do ia = 1, ncar
        ax = cart_lx(ia, La); ay = cart_ly(ia, La); az = cart_lz(ia, La)
        do ix = 0, ax
            do iy = 0, ay
                do iz = 0, az
                    p = ix + iy + iz
                    h_poly(:, p, ia) = h_poly(:, p, ia) + px(:, ix, ax) * py(:, iy, ay) * pz(:, iz, az)
                end do
            end do
        end do
    end do

    do l = 0, l_proj_max
        if (.not. has_l(l)) cycle
        do m = -l, l
            lm = l * l + l + m + 1
            do lam = 0, La + l
                wp = real(2 * lam + 1, dp) * ecp_leb_w * ecp_leb_S(lm, :) * Plam(:, lam)
                do p = 0, La
                    if (lam < max(0, l - p) .or. lam > l + p .or. mod(l + p + lam, 2) /= 0) cycle
                    do ia = 1, ncar
                        ang2(ia, p, lam, lm) = dot_product(wp, h_poly(:, p, ia))
                    end do
                end do
            end do
        end do
    end do
end subroutine ecp_build_shell_ang2

!-------------------------------------------------------------------------------
! [PUBLIC] eri_calc_1e_ECP
! Purpose : Evaluate exact scalar semi-local effective core potential (ECP)
!           one-electron matrix elements <mu | sum_C U_ECP^C | nu> strictly in
!           env's AO basis (Cartesian or spherical, L <= 5, ECP L <= 5),
!           ready to add directly into H_core = T + V_ne + V_ecp.
! Usage   : Uses standard Gaussian / BSE / PySCF difference-channel parameters
!           in ecp_atoms(:): l_chan = -1 for local U_loc, l_chan = 0..MAX_ECP_L
!           for projector (U_l - U_loc), radial factor d*r^(n-2)*exp(-zeta*r^2).
!           Reuses Multiwfn's Lebedev-Laikov.F (194-pt grid) for exact angular
!           tables and 48-pt peak-centered Gauss-Legendre radial quadrature with
!           scaled modified spherical Bessel functions M_l(z) = exp(-z)*i_l(z).
!           Screens shells per ECP center via exact lower bound eta_min(A,C) so
!           non-local ligand-M-ligand Type-2 pairs (small direct overlap K_AB)
!           are never dropped. Parallelized with OpenMP over active shell pairs.
! Args    : env        (in)       - Initialized eri_env_t
!           ecp_atoms  (in)       - Array of ecp_atom_t descriptors (only centers
!                                   with ECP needed; nterm <= 0 entries skipped)
!           V_ecp      (out)      - Symmetric total ECP matrix (nbasis, nbasis)
!           V_ecp_atom (out, opt) - Per-ECP-center matrices (nbasis,nbasis,necp)
!                                   such that sum(V_ecp_atom, dim=3) == V_ecp
!           thresh_in  (in, opt)  - Screening threshold (default: 1.0e-14_dp)
!           ierr       (out, opt) - Status: 0 = OK, 1 = invalid ECP term/arrays,
!                                   2 = invalid atom center index (<0 or >ncenter)
!-------------------------------------------------------------------------------
subroutine eri_calc_1e_ECP(env, ecp_atoms, V_ecp, V_ecp_atom, thresh_in, ierr)
    type(eri_env_t), intent(in) :: env
    type(ecp_atom_t), intent(in) :: ecp_atoms(:)
    real(dp), intent(out) :: V_ecp(env%nbasis, env%nbasis)
    real(dp), intent(out), optional :: V_ecp_atom(env%nbasis, env%nbasis, size(ecp_atoms))
    real(dp), intent(in), optional :: thresh_in
    integer, intent(out), optional :: ierr

    integer :: necp, nbas, nsh, ic, t, ish, jsh, nact, npact, ip_act, idx_a, idx_b
    integer :: La, Lb, Lab, nca, ncb, nba, nbb, ip, jp, l, m, lm, l1, l2, lam, pa, pb
    integer :: l_proj_max, n_loc, lam1_max, lam2_max, ny_loc, im, n, ia, ib, i0, j0, mu, nu
    integer :: ax, ay, az, bx, by, bz, ix, iy, iz, err_loc
    real(dp) :: thresh, eta_cut, Cxyz(3), zeta_min, ea_min, A_C(3), B_C(3), AB(3)
    real(dp) :: A_dist, B_dist, AB2, ea, eb, p, P_C(3), P_dist, c_ab, gamma, eta, pref, r0
    real(dp) :: qval, vb, d_t, z_t, v_sum
    real(dp) :: S_P(ECP_NY_TOT), G_loc(0:2*MAX_L, ECP_NY_TOT), W_mon(ECP_NMON)
    real(dp) :: R1(0:2*MAX_L, 0:ECP_LMAX_Y, 0:0), R2(0:2*MAX_L, 0:ECP_LMAX_Y, 0:ECP_LMAX_Y)
    real(dp) :: Q2(0:2*MAX_L, 0:ECP_LMAX_Y, 0:ECP_LMAX_Y)
    real(dp) :: conv_x(0:2*MAX_L, 0:MAX_L, 0:MAX_L), conv_y(0:2*MAX_L, 0:MAX_L, 0:MAX_L)
    real(dp) :: conv_z(0:2*MAX_L, 0:MAX_L, 0:MAX_L)
    real(dp) :: V_car(MAX_CART, MAX_CART), V_act(MAX_CART, MAX_CART), tmp_m(MAX_CART, MAX_CART)
    logical :: do_atom, has_l(0:MAX_ECP_L), any_loc, any_q2
    integer, allocatable :: act_sh(:), pair_a(:), pair_b(:)
    real(dp), allocatable :: sh_dist(:), V_c(:,:)
    type(ecp_shang_t), allocatable :: sh_ang(:)

    nbas = env%nbasis; nsh = env%nshell; necp = size(ecp_atoms)
    do_atom = present(V_ecp_atom)
    thresh  = 1.0e-14_dp; if (present(thresh_in)) thresh = max(thresh_in, 1.0e-30_dp)
    eta_cut = max(60.0_dp, -log(thresh) + 25.0_dp)
    V_ecp = 0.0_dp; if (do_atom) V_ecp_atom = 0.0_dp
    if (present(ierr)) ierr = 0
    if (.not. env%initialized .or. necp == 0 .or. nsh == 0) return

    err_loc = 0
    do ic = 1, necp
        if (ecp_atoms(ic)%nterm <= 0) cycle
        if (ecp_atoms(ic)%center < 0 .or. ecp_atoms(ic)%center > ncenter) then
            err_loc = 2; exit
        end if
        if (.not. (allocated(ecp_atoms(ic)%l_chan) .and. allocated(ecp_atoms(ic)%n_pow) .and. &
                   allocated(ecp_atoms(ic)%exps)   .and. allocated(ecp_atoms(ic)%coeffs))) then
            err_loc = 1; exit
        end if
        if (min(size(ecp_atoms(ic)%l_chan), size(ecp_atoms(ic)%n_pow), &
                size(ecp_atoms(ic)%exps),   size(ecp_atoms(ic)%coeffs)) < ecp_atoms(ic)%nterm) then
            err_loc = 1; exit
        end if
        if (any(ecp_atoms(ic)%l_chan(1:ecp_atoms(ic)%nterm) < -1) .or. &
            any(ecp_atoms(ic)%l_chan(1:ecp_atoms(ic)%nterm) > MAX_ECP_L) .or. &
            any(ecp_atoms(ic)%n_pow(1:ecp_atoms(ic)%nterm)  < 0) .or. &
            any(ecp_atoms(ic)%exps(1:ecp_atoms(ic)%nterm)   <= 0.0_dp)) then
            err_loc = 1; exit
        end if
    end do
    if (err_loc /= 0) then; if (present(ierr)) ierr = err_loc; return; end if

    call ensure_ecp_init()
    allocate(V_c(nbas, nbas), act_sh(nsh), sh_dist(nsh))

    do ic = 1, necp
        if (ecp_atoms(ic)%nterm <= 0) cycle
        if (ecp_atoms(ic)%center > 0) then
            Cxyz = [ a(ecp_atoms(ic)%center)%x, a(ecp_atoms(ic)%center)%y, a(ecp_atoms(ic)%center)%z ]
        else
            Cxyz = ecp_atoms(ic)%coord
        end if

        n_loc = 0; l_proj_max = -1; has_l = .false.; zeta_min = huge(1.0_dp)
        do t = 1, ecp_atoms(ic)%nterm
            if (ecp_atoms(ic)%coeffs(t) == 0.0_dp) cycle
            zeta_min = min(zeta_min, ecp_atoms(ic)%exps(t))
            l = ecp_atoms(ic)%l_chan(t)
            if (l == -1) then; n_loc = n_loc + 1
            else; has_l(l) = .true.; l_proj_max = max(l_proj_max, l)
            end if
        end do
        if (n_loc == 0 .and. l_proj_max < 0) cycle

        nact = 0
        do ish = 1, nsh
            A_C = env%shells(ish)%coord - Cxyz
            A_dist = sqrt(dot_product(A_C, A_C))
            ea_min = minval(env%shells(ish)%exps(1:env%shells(ish)%nprim))
            if ((ea_min * zeta_min / (ea_min + zeta_min)) * A_dist * A_dist > eta_cut) cycle
            nact = nact + 1; act_sh(nact) = ish; sh_dist(nact) = A_dist
        end do
        if (nact == 0) cycle

        if (l_proj_max >= 0) then
            allocate(sh_ang(nact))
            !$OMP PARALLEL DO SCHEDULE(dynamic) PRIVATE(idx_a, ish, A_C) &
            !$OMP SHARED(nact, act_sh, env, Cxyz, l_proj_max, has_l, sh_ang) NUM_THREADS(nthreads)
            do idx_a = 1, nact
                ish = act_sh(idx_a)
                A_C = env%shells(ish)%coord - Cxyz
                call ecp_build_shell_ang2(env%shells(ish)%L, l_proj_max, has_l(0:l_proj_max), A_C, sh_ang(idx_a)%ang2)
            end do
            !$OMP END PARALLEL DO
        end if

        npact = nact * (nact + 1) / 2
        allocate(pair_a(npact), pair_b(npact))
        ip_act = 0
        do idx_a = 1, nact
            do idx_b = 1, idx_a
                ip_act = ip_act + 1; pair_a(ip_act) = idx_a; pair_b(ip_act) = idx_b
            end do
        end do

        V_c = 0.0_dp
        !$OMP PARALLEL DO SCHEDULE(dynamic, 4) &
        !$OMP PRIVATE(ip_act, idx_a, idx_b, ish, jsh, La, Lb, Lab, nca, ncb, nba, nbb, &
        !$OMP A_C, B_C, AB, A_dist, B_dist, AB2, ip, jp, ea, eb, c_ab, p, P_C, P_dist, &
        !$OMP t, l, m, lm, l1, l2, lam, pa, pb, lam1_max, lam2_max, ny_loc, im, n, &
        !$OMP ia, ib, ax, ay, az, bx, by, bz, ix, iy, iz, i0, j0, mu, nu, &
        !$OMP gamma, eta, pref, r0, qval, vb, d_t, z_t, v_sum, any_loc, any_q2, &
        !$OMP S_P, G_loc, W_mon, R1, R2, Q2, conv_x, conv_y, conv_z, V_car, V_act, tmp_m) &
        !$OMP SHARED(npact, pair_a, pair_b, act_sh, sh_dist, env, ecp_atoms, ic, Cxyz, &
        !$OMP n_loc, l_proj_max, has_l, eta_cut, sh_ang, V_c) NUM_THREADS(nthreads)
        do ip_act = 1, npact
            idx_a = pair_a(ip_act); idx_b = pair_b(ip_act)
            ish   = act_sh(idx_a);  jsh   = act_sh(idx_b)
            La = env%shells(ish)%L;    Lb  = env%shells(jsh)%L;   Lab = La + Lb
            nca = env%shells(ish)%ncar; ncb = env%shells(jsh)%ncar
            nba = env%shells(ish)%nbas; nbb = env%shells(jsh)%nbas
            A_C = env%shells(ish)%coord - Cxyz; B_C = env%shells(jsh)%coord - Cxyz
            AB  = env%shells(ish)%coord - env%shells(jsh)%coord
            A_dist = sh_dist(idx_a); B_dist = sh_dist(idx_b); AB2 = dot_product(AB, AB)
            V_car(1:nca, 1:ncb) = 0.0_dp

            ! Type-1: Local channel U_loc(r) (l_chan == -1)
            if (n_loc > 0) then
                ny_loc = (Lab + 1)**2; G_loc(0:Lab, 1:ny_loc) = 0.0_dp; any_loc = .false.
                do ip = 1, env%shells(ish)%nprim
                    ea = env%shells(ish)%exps(ip)
                    do jp = 1, env%shells(jsh)%nprim
                        eb = env%shells(jsh)%exps(jp)
                        c_ab = env%shells(ish)%coeffs(ip) * env%shells(jsh)%coeffs(jp)
                        p = ea + eb
                        if (abs(c_ab) <= 1.0e-30_dp .or. (ea * eb / p) * AB2 > eta_cut) cycle
                        P_C = (ea * A_C + eb * B_C) / p; P_dist = sqrt(dot_product(P_C, P_C))
                        if (P_dist > 1.0e-14_dp) then
                            call eval_real_sph_harm(Lab, P_C / P_dist, S_P(1:ny_loc))
                        else
                            S_P(1:ny_loc) = 0.0_dp; S_P(1) = 1.0_dp / sqrt(4.0_dp * PI_DP)
                        end if
                        do t = 1, ecp_atoms(ic)%nterm
                            if (ecp_atoms(ic)%l_chan(t) /= -1 .or. ecp_atoms(ic)%coeffs(t) == 0.0_dp) cycle
                            d_t = ecp_atoms(ic)%coeffs(t); z_t = ecp_atoms(ic)%exps(t)
                            gamma = p + z_t
                            eta = (ea * eb / p) * AB2 + (p * z_t / gamma) * P_dist * P_dist
                            if (eta > eta_cut) cycle
                            pref = (4.0_dp * PI_DP) * c_ab * d_t * exp(-eta)
                            if (abs(pref) <= 1.0e-35_dp) cycle
                            r0 = (p * P_dist) / gamma
                            call ecp_radial_int(Lab, Lab, 0, ecp_atoms(ic)%n_pow(t), gamma, r0, &
                                                2.0_dp * p * P_dist, 0.0_dp, R1(0:Lab, 0:Lab, 0:0))
                            any_loc = .true.
                            do lam = 0, Lab
                                if (P_dist <= 1.0e-14_dp .and. lam > 0) exit
                                do m = -lam, lam
                                    lm = lam * lam + lam + m + 1; qval = pref * S_P(lm)
                                    if (qval == 0.0_dp) cycle
                                    do n = lam, Lab, 2
                                        G_loc(n, lm) = G_loc(n, lm) + qval * R1(n, lam, 0)
                                    end do
                                end do
                            end do
                        end do
                    end do
                end do
                if (any_loc) then
                    do im = 1, ecp_mono_off(Lab + 1) - 1
                        n = ecp_mono_lx(im) + ecp_mono_ly(im) + ecp_mono_lz(im); v_sum = 0.0_dp
                        do lam = mod(n, 2), n, 2
                            do m = -lam, lam
                                lm = lam * lam + lam + m + 1
                                v_sum = v_sum + ecp_ang1(lm, im) * G_loc(n, lm)
                            end do
                        end do
                        W_mon(im) = v_sum
                    end do
                    call ecp_shift_conv1d(La, Lb, -A_C(1), -B_C(1), conv_x(0:Lab, 0:La, 0:Lb))
                    call ecp_shift_conv1d(La, Lb, -A_C(2), -B_C(2), conv_y(0:Lab, 0:La, 0:Lb))
                    call ecp_shift_conv1d(La, Lb, -A_C(3), -B_C(3), conv_z(0:Lab, 0:La, 0:Lb))
                    do ib = 1, ncb
                        bx = cart_lx(ib, Lb); by = cart_ly(ib, Lb); bz = cart_lz(ib, Lb)
                        do ia = 1, nca
                            ax = cart_lx(ia, La); ay = cart_ly(ia, La); az = cart_lz(ia, La)
                            v_sum = 0.0_dp
                            do iz = 0, az + bz
                                if (conv_z(iz, az, bz) == 0.0_dp) cycle
                                do iy = 0, ay + by
                                    if (conv_y(iy, ay, by) == 0.0_dp) cycle
                                    qval = conv_y(iy, ay, by) * conv_z(iz, az, bz)
                                    do ix = 0, ax + bx
                                        if (conv_x(ix, ax, bx) /= 0.0_dp) v_sum = v_sum + &
                                            (conv_x(ix, ax, bx) * qval) * W_mon(ecp_mono_idx(ix, iy, iz))
                                    end do
                                end do
                            end do
                            V_car(ia, ib) = V_car(ia, ib) + v_sum
                        end do
                    end do
                end if
            end if

            ! Type-2: Semi-local projector channels (U_l - U_loc) * P_l (l >= 0)
            do l = 0, l_proj_max
                if (.not. has_l(l)) cycle
                if (A_dist <= 1.0e-14_dp .and. (l > La .or. mod(La - l, 2) /= 0)) cycle
                if (B_dist <= 1.0e-14_dp .and. (l > Lb .or. mod(Lb - l, 2) /= 0)) cycle
                lam1_max = merge(0, La + l, A_dist <= 1.0e-14_dp)
                lam2_max = merge(0, Lb + l, B_dist <= 1.0e-14_dp)
                Q2(0:Lab, 0:lam1_max, 0:lam2_max) = 0.0_dp; any_q2 = .false.
                do ip = 1, env%shells(ish)%nprim
                    ea = env%shells(ish)%exps(ip)
                    do jp = 1, env%shells(jsh)%nprim
                        eb = env%shells(jsh)%exps(jp)
                        c_ab = env%shells(ish)%coeffs(ip) * env%shells(jsh)%coeffs(jp)
                        if (abs(c_ab) <= 1.0e-30_dp) cycle
                        do t = 1, ecp_atoms(ic)%nterm
                            if (ecp_atoms(ic)%l_chan(t) /= l .or. ecp_atoms(ic)%coeffs(t) == 0.0_dp) cycle
                            d_t = ecp_atoms(ic)%coeffs(t); z_t = ecp_atoms(ic)%exps(t)
                            gamma = ea + eb + z_t
                            eta = (ea * eb * (A_dist - B_dist)**2 + &
                                   ea * z_t * A_dist * A_dist + eb * z_t * B_dist * B_dist) / gamma
                            if (eta > eta_cut) cycle
                            pref = c_ab * d_t * exp(-eta)
                            if (abs(pref) <= 1.0e-35_dp) cycle
                            r0 = (ea * A_dist + eb * B_dist) / gamma
                            call ecp_radial_int(Lab, lam1_max, lam2_max, ecp_atoms(ic)%n_pow(t), &
                                                gamma, r0, 2.0_dp * ea * A_dist, 2.0_dp * eb * B_dist, &
                                                R2(0:Lab, 0:lam1_max, 0:lam2_max))
                            Q2(0:Lab, 0:lam1_max, 0:lam2_max) = Q2(0:Lab, 0:lam1_max, 0:lam2_max) + &
                                pref * R2(0:Lab, 0:lam1_max, 0:lam2_max)
                            any_q2 = .true.
                        end do
                    end do
                end do
                if (.not. any_q2) cycle
                do pb = 0, Lb
                    do l2 = 0, lam2_max
                        if (B_dist > 1.0e-14_dp) then
                            if (l2 < max(0, l - pb) .or. l2 > l + pb .or. mod(l + pb + l2, 2) /= 0) cycle
                        else if (pb /= Lb .or. l2 /= 0) then
                            cycle
                        end if
                        do pa = 0, La
                            do l1 = 0, lam1_max
                                if (A_dist > 1.0e-14_dp) then
                                    if (l1 < max(0, l - pa) .or. l1 > l + pa .or. mod(l + pa + l1, 2) /= 0) cycle
                                else if (pa /= La .or. l1 /= 0) then
                                    cycle
                                end if
                                qval = Q2(pa + pb, l1, l2)
                                if (abs(qval) <= 1.0e-35_dp) cycle
                                do m = -l, l
                                    lm = l * l + l + m + 1
                                    do ib = 1, ncb
                                        vb = sh_ang(idx_b)%ang2(ib, pb, l2, lm)
                                        if (vb /= 0.0_dp) V_car(1:nca, ib) = V_car(1:nca, ib) + &
                                            (qval * vb) * sh_ang(idx_a)%ang2(1:nca, pa, l1, lm)
                                    end do
                                end do
                            end do
                        end do
                    end do
                end do
            end do

            call transform_1e_block(env%shells(ish), env%shells(jsh), &
                                    V_car(1:nca, 1:ncb), V_act(1:nba, 1:nbb), tmp_m)
            i0 = env%shells(ish)%bas_start; j0 = env%shells(jsh)%bas_start
            do ib = 1, nbb
                nu = j0 + ib - 1
                do ia = 1, nba
                    mu = i0 + ia - 1
                    V_c(mu, nu) = V_act(ia, ib); V_c(nu, mu) = V_act(ia, ib)
                end do
            end do
        end do
        !$OMP END PARALLEL DO

        V_ecp = V_ecp + V_c
        if (do_atom) V_ecp_atom(:, :, ic) = V_c
        deallocate(pair_a, pair_b)
        if (l_proj_max >= 0) then
            do idx_a = 1, nact
                if (allocated(sh_ang(idx_a)%ang2)) deallocate(sh_ang(idx_a)%ang2)
            end do
            deallocate(sh_ang)
        end if
    end do
    deallocate(V_c, act_sh, sh_dist)
end subroutine eri_calc_1e_ECP

!-------------------------------------------------------------------------------
! [PUBLIC] eri_calc_HF_energy
! Purpose : Compute the single-determinant Hartree-Fock energy functional and
!           its components (E_tot = E_nn + E_kin + E_vne + E_J + E_K) for the
!           wavefunction currently loaded in Multiwfn's defvar.
! Usage   : Handles RHF, UHF, ROHF, and general fractional/natural orbitals
!           (from 1-RDM) across both contracted (.fch/.mwfn/.molden/.gms) and
!           primitive-only (.wfn/.wfx) inputs. Manages eri_init / eri_free
!           internally. Skips ghost Bq atoms (|charge| <= 1e-14); excludes ECP
!           1e core potentials and periodic boundary conditions.
! Args    : E_tot, E_nn, E_kin, E_vne, E_J, E_K (out)     - Energies in Hartree
!           ierr                                (out)     - 0 = OK, 1 = L>MAX_L,
!                                                           2 = no wfn loaded,
!                                                           3 = Ptot unallocated
!           show_prog_in                        (in, opt) - Print stages & showprog
!                                                           bar (default: .false.)
!-------------------------------------------------------------------------------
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
!-------------------------------------------------------------------------------
! [EXTERNAL] calc_HF_energy_val
! Purpose : Silent non-module wrapper around eri_calc_HF_energy callable from
!           legacy Multiwfn source files without "use eri_mod".
! Usage   : Evaluates HF energy components without console output or progress bar.
! Args    : E_tot, E_nn, E_kin, E_vne, E_J, E_K (out) - Energies in Hartree
!           ierr                                (out) - Error code (0 = OK)
!-------------------------------------------------------------------------------
subroutine calc_HF_energy_val(E_tot, E_nn, E_kin, E_vne, E_J, E_K, ierr)
    use eri_mod
    implicit none
    real(dp), intent(out) :: E_tot, E_nn, E_kin, E_vne, E_J, E_K
    integer, intent(out) :: ierr

    call eri_calc_HF_energy(E_tot, E_nn, E_kin, E_vne, E_J, E_K, ierr, show_prog_in=.false.)
end subroutine calc_HF_energy_val

!-------------------------------------------------------------------------------
! [EXTERNAL] calc_HF_energy
! Purpose : Interactive/CLI Multiwfn entry point (main function 1000, subfunction
!           87) to evaluate and display the Hartree-Fock energy decomposition.
! Usage   : Checks for PBC, ECP, EDF, and multiconfigurational wavefunctions,
!           calls eri_calc_HF_energy(..., show_prog_in=.true.), and prints
!           E_nn, E_T, E_Vne, E_1e, E_J, E_K, E_2e, E_tot, Tr(P*S), virial
!           ratio (-V/T), difference vs loaded totenergy, and wall-clock time.
! Args    : None (operates on currently loaded wavefunction in defvar)
!-------------------------------------------------------------------------------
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

!-------------------------------------------------------------------------------
! [EXTERNAL] show_orb2eint
! Purpose : Interactive Multiwfn entry point (main function 200, subfunction 17)
!           for evaluating and exporting two-electron integrals between orbitals
!           or AO basis functions using eri_mod (1/r12, erf, and erfc operators).
! Usage   : Requires a loaded wavefunction with basis function information
!           (CObasa / shtype, non-PBC). Provides options for single-pair J/K,
!           batch unique-pair MO J/K export (orb2eint.txt), general 4-MO (ij|kl),
!           and streaming canonical 8-fold AO ERI export (AO2eint.txt).
! Args    : None (operates on currently loaded wavefunction in defvar)
!-------------------------------------------------------------------------------
subroutine show_orb2eint
use defvar
use util
use eri_mod
implicit none

type(eri_env_t) :: env
logical :: is_unres
integer :: ierr, ierr_io, isel, iopsel, nmo_a, nmo_b, nmo_avail
integer :: rs_mode, cached_i, cached_rs
integer :: iorb, jorb, korb, lorb, i_use, j_use, ia, ib, nraw, nsel, i, j, k, itmp
integer :: iwall1, iwall2
integer(i8) :: npair_ao, nmax_eri, nwritten, npairs_mo
real(dp) :: omega, omega_new, cached_omega, prt_thresh
real(dp) :: Jval, Kval, eri_val, cnu
character(len=200) :: c200tmp, opstr, cthr
character(len=2000) :: c2000tmp
integer, allocatable :: raw_list(:), orb_list(:)
real(dp), allocatable :: ci(:), cj(:), ck(:), cl(:), D_mat(:,:), J_cache(:,:), K_cache(:,:)
real(dp), allocatable :: C_sel(:,:), Jmo(:,:), Kmo(:,:)

if (.not. allocated(CObasa) .or. nbasis <= 0 .or. nshell <= 0 .or. .not. allocated(shtype)) then
    write(*,"(a)") " Error: Input file does not contain basis function information!"
    write(*,"(a)") " See Section 2.5 of Multiwfn manual for detail."
    write(*,*) "Press ENTER button to return"
    read(*,*)
    return
end if
if (ifPBC /= 0) then
    write(*,"(a)") " Error: Periodic boundary condition (PBC) is not supported by this function!"
    write(*,*) "Press ENTER button to return"
    read(*,*)
    return
end if
if (nEDFprims > 0) then
    write(*,"(a)") " Note: EDF inner-core density is not included in two-electron integrals."
end if

write(*,*)
write(*,"(a)") " Initializing two-electron integral engine (shell pairs & Schwarz bounds)..."
call eri_init(env, 1.0e-14_dp, ierr, show_prog_in=.true.)
if (ierr /= 0) then
    if (ierr == 1) then
        write(*,"(a,i0,a)") " Error: Basis angular momentum exceeds L = ", MAX_L, " (h), not supported!"
    else
        write(*,"(a,i0)") " Error: Failed to initialize two-electron integral engine, code: ", ierr
    end if
    write(*,*) "Press ENTER button to return"
    read(*,*)
    return
end if

is_unres = (wfntype == 1 .or. wfntype == 4) .and. allocated(CObasb)
nmo_a = size(CObasa, 2)
if (is_unres) then
    nmo_b = size(CObasb, 2)
    nmo_avail = min(nmo, nmo_a + nmo_b)
else
    nmo_b = 0
    nmo_avail = min(nmo, nmo_a)
end if

rs_mode = RS_FULL
omega = 0.0_dp
cached_i = 0
cached_rs = -1
cached_omega = -1.0_dp
write(*,"(a)") " Note: Chemist's notation (ij|kl) is used throughout this function"

do while (.true.)
    call format_op_str(rs_mode, omega, opstr)
    write(*,*)
    call menutitle("Two-electron integrals between orbitals or basis functions",6,1)
    write(*,"(a)") " -1 Select operator, current: " // trim(opstr)
    write(*,"(a)") " 0 Return"
    write(*,"(a)") " 1 Calculate Coulomb (ii|jj) and exchange (ij|ij) between two orbitals"
    write(*,"(a)") " 2 Output Coulomb and exchange integrals between orbitals to orb2eint.txt"
    write(*,"(a)") " 3 Calculate general two-electron integral (ij|kl) for four orbitals"
    write(*,"(a)") " 4 Output all two-electron integrals between basis functions to AO2eint.txt"
    read(*, *, iostat=ierr_io) isel
    if (ierr_io /= 0) then
        write(*,*) "Invalid input, please enter an integer option!"
        cycle
    end if

    if (isel == 0) then
        exit

    !---------------------------------------------------------------------------
    ! Option -1: Select two-electron operator (1/r12, erf, erfc)
    !---------------------------------------------------------------------------
    else if (isel == -1) then
        write(*,*)
        write(*,*) "Select two-electron operator:"
        write(*,*) "1 Standard Coulomb operator: 1 / r12"
        write(*,*) "2 Long-range attenuated Coulomb operator: erf(omega * r12) / r12"
        write(*,*) "3 Short-range attenuated Coulomb operator: erfc(omega * r12) / r12"
        read(*, *, iostat=ierr_io) iopsel
        if (ierr_io /= 0) then
            write(*,*) "Invalid input, operator unchanged."
            cycle
        end if
        if (iopsel == 1) then
            rs_mode = RS_FULL
            omega = 0.0_dp
            cached_i = 0
            write(*,*) "Done! Operator set to standard 1 / r12"
        else if (iopsel == 2 .or. iopsel == 3) then
            write(*,"(a)") " Input range-separation omega in Bohr^-1 (must be > 0), e.g. 0.33"
            read(*, *, iostat=ierr_io) omega_new
            if (ierr_io /= 0 .or. omega_new <= 0.0_dp) then
                write(*,"(a)") " Error: omega must be a positive number! Operator unchanged."
                cycle
            end if
            omega = omega_new
            if (iopsel == 2) then
                rs_mode = RS_LR
            else
                rs_mode = RS_SR
            end if
            cached_i = 0
            call format_op_str(rs_mode, omega, opstr)
            write(*,"(a)") " Done! Operator set to " // trim(opstr)
        else
            write(*,*) "Invalid option, operator unchanged."
        end if

    !---------------------------------------------------------------------------
    ! Option 1: Coulomb (ii|jj) and exchange (ij|ij) between two orbitals
    !---------------------------------------------------------------------------
    else if (isel == 1) then
        if (.not. allocated(ci)) allocate(ci(nbasis), cj(nbasis), D_mat(nbasis, nbasis))
        if (.not. allocated(J_cache)) allocate(J_cache(nbasis, nbasis), K_cache(nbasis, nbasis))
        call print_orb_range_hint()
        do while (.true.)
            write(*,*)
            write(*,*) "Input indices of two orbitals, e.g. 4,10"
            write(*,*) "Press ENTER directly to return"
            read(*, "(a)") c200tmp
            if (len_trim(c200tmp) == 0) exit
            read(c200tmp, *, iostat=ierr_io) iorb, jorb
            if (ierr_io /= 0) then
                write(*,"(a)") " Invalid input! Enter two orbital indices separated by comma or space."
                cycle
            end if
            if (iorb < 1 .or. iorb > nmo_avail .or. jorb < 1 .or. jorb > nmo_avail) then
                write(*,"(a,i0)") " Error: Orbital indices must be between 1 and ", nmo_avail
                cycle
            end if

            if (cached_i == iorb .and. cached_rs == rs_mode .and. abs(cached_omega - omega) <= 1.0e-15_dp) then
                i_use = iorb
                j_use = jorb
            else if (cached_i == jorb .and. cached_rs == rs_mode .and. abs(cached_omega - omega) <= 1.0e-15_dp) then
                i_use = jorb
                j_use = iorb
            else
                write(*,*) "Calculating..."
                call walltime(iwall1)
                call get_mo_vec(iorb, ci)
                do j = 1, nbasis
                    cnu = ci(j)
                    do i = 1, nbasis
                        D_mat(i, j) = ci(i) * cnu
                    end do
                end do
                call eri_build_JK(env, D_mat, J_mat=J_cache, K_mat=K_cache, do_J=.true., do_K=.true., &
                                  thresh_in=1.0e-13_dp, omega_in=omega, rs_mode_in=rs_mode, is_sym_in=.true.)
                call walltime(iwall2)
                cached_i = iorb
                cached_rs = rs_mode
                cached_omega = omega
                i_use = iorb
                j_use = jorb
                if (iwall2 - iwall1 > 0) then
                    write(*,"(a,i0,a)") " Calculation took wall clock time ", iwall2 - iwall1, " s"
                end if
            end if

            call get_mo_vec(j_use, cj)
            Jval = dot_product(cj, matmul(J_cache, cj))
            if (iorb == jorb) then
                Kval = Jval
            else
                Kval = dot_product(cj, matmul(K_cache, cj))
            end if

            call print_val_units(" Coulomb integral (ii|jj):", Jval)
            call print_val_units(" Exchange integral (ij|ij):", Kval)
            if (is_unres .and. allocated(MOtype)) then
                if (MOtype(iorb) /= MOtype(jorb)) then
                    write(*,"(a)") " Note: Opposite-spin orbitals; the exchange value above is the spatial"
                    write(*,"(a)") "       integral (ij|ij) (spin-orbital exchange is 0 by orthogonality)."
                end if
            end if
        end do

    !---------------------------------------------------------------------------
    ! Option 2: Output unique-pair J_ij and K_ij to orb2eint.txt
    !---------------------------------------------------------------------------
    else if (isel == 2) then
        call print_orb_range_hint()
        write(*,"(a)") " Input orbital indices/ranges, e.g. 1-10,15,20-25"
        write(*,"(a)") " Hint: Press ENTER for all orbitals, ""o"" for occupied, ""q"" to return"
        read(*, "(a)") c2000tmp
        c2000tmp = adjustl(c2000tmp)

        if (trim(c2000tmp) == "q" .or. trim(c2000tmp) == "Q") cycle

        if (len_trim(c2000tmp) == 0) then
            nsel = nmo_avail
            allocate(orb_list(nsel))
            do i = 1, nsel
                orb_list(i) = i
            end do
        else if (trim(c2000tmp) == "o" .or. trim(c2000tmp) == "O") then
            nsel = 0
            do i = 1, nmo_avail
                if (MOocc(i) > 1.0e-8_dp) nsel = nsel + 1
            end do
            if (nsel == 0) then
                write(*,*) "Error: No occupied orbitals found!"
                cycle
            end if
            allocate(orb_list(nsel))
            k = 0
            do i = 1, nmo_avail
                if (MOocc(i) > 1.0e-8_dp) then
                    k = k + 1
                    orb_list(k) = i
                end if
            end do
        else
            if (.not. is_valid_range_str(c2000tmp)) then
                write(*,"(a)") " Error: Invalid range string! Use digits, commas, hyphens, e.g. 1-10,15"
                cycle
            end if
            call str2arr(c2000tmp, nraw)
            if (nraw <= 0) then
                write(*,*) "Error: No orbitals selected!"
                cycle
            end if
            allocate(raw_list(nraw))
            call str2arr(c2000tmp, nraw, raw_list)
            if (any(raw_list < 1) .or. any(raw_list > nmo_avail)) then
                write(*,"(a,i0)") " Error: Orbital indices must be between 1 and ", nmo_avail
                deallocate(raw_list)
                cycle
            end if
            ! Sort ascending and deduplicate so output contains strictly unique pairs i <= j
            do i = 1, nraw - 1
                k = i
                do j = i + 1, nraw
                    if (raw_list(j) < raw_list(k)) k = j
                end do
                if (k /= i) then
                    itmp = raw_list(i)
                    raw_list(i) = raw_list(k)
                    raw_list(k) = itmp
                end if
            end do
            nsel = 1
            do i = 2, nraw
                if (raw_list(i) /= raw_list(nsel)) then
                    nsel = nsel + 1
                    raw_list(nsel) = raw_list(i)
                end if
            end do
            allocate(orb_list(nsel))
            orb_list(1:nsel) = raw_list(1:nsel)
            deallocate(raw_list)
        end if

        npairs_mo = int(nsel, i8) * int(nsel + 1, i8) / 2_i8
        write(*,"(a,i0,a,i0,a)") " Calculating J and K for ", nsel, " orbitals (", npairs_mo, " unique pairs)..."
        allocate(C_sel(nbasis, nsel), Jmo(nsel, nsel), Kmo(nsel, nsel))
        do ia = 1, nsel
            call get_mo_vec(orb_list(ia), C_sel(1:nbasis, ia))
        end do

        call walltime(iwall1)
        call eri_calc_mo_JK_pairs(env, C_sel, nsel, Jmo, Kmo, thresh_in=1.0e-13_dp, &
                                  omega_in=omega, rs_mode_in=rs_mode, show_prog_in=.true.)
        call walltime(iwall2)

        open(10, file="orb2eint.txt", status="replace")
        do ia = 1, nsel
            do ib = ia, nsel
                write(10, "(2i8,2x,2ES22.12E3)") orb_list(ia), orb_list(ib), Jmo(ia, ib), Kmo(ia, ib)
            end do
        end do
        close(10)

        deallocate(C_sel, Jmo, Kmo, orb_list)

        call format_op_str(rs_mode, omega, opstr)
        write(*,"(a,i0,a)") " Done! Calculation took wall clock time ", iwall2 - iwall1, " s"
        write(*,"(a,i0,a)") " Exported ", npairs_mo, " unique orbital pairs to orb2eint.txt"
        write(*,"(a)") " Operator: " // trim(opstr)
        write(*,"(a)") " Columns 1-2: Orbital indices i, j (i <= j)"
        write(*,"(a)") " Column 3:    Spatial Coulomb integral J_ij = (ii|jj) (a.u.)"
        write(*,"(a)") " Column 4:    Spatial exchange integral K_ij = (ij|ij) (a.u.)"
        if (is_unres) then
            write(*,"(a)") " Note: For UHF, spin-orbital exchange is 0 between opposite-spin MOs."
        end if

    !---------------------------------------------------------------------------
    ! Option 3: General two-electron integral (ij|kl) for four orbitals
    !---------------------------------------------------------------------------
    else if (isel == 3) then
        if (.not. allocated(ci)) allocate(ci(nbasis), cj(nbasis), D_mat(nbasis, nbasis))
        if (.not. allocated(ck)) allocate(ck(nbasis), cl(nbasis))
        call print_orb_range_hint()
        do while (.true.)
            write(*,*)
            write(*,"(a)") " Input four orbital indices i,j,k,l for (ij|kl), e.g. 3,9,6,10"
            write(*,"(a)") " Press ENTER directly to return"
            read(*, "(a)") c200tmp
            if (len_trim(c200tmp) == 0) exit
            read(c200tmp, *, iostat=ierr_io) iorb, jorb, korb, lorb
            if (ierr_io /= 0) then
                write(*,"(a)") " Invalid input! Enter four orbital indices separated by comma or space."
                cycle
            end if
            if (iorb < 1 .or. iorb > nmo_avail .or. jorb < 1 .or. jorb > nmo_avail .or. &
                korb < 1 .or. korb > nmo_avail .or. lorb < 1 .or. lorb > nmo_avail) then
                write(*,"(a,i0)") " Error: Orbital indices must be between 1 and ", nmo_avail
                cycle
            end if

            call get_mo_vec(iorb, ci)
            call get_mo_vec(jorb, cj)
            call get_mo_vec(korb, ck)
            call get_mo_vec(lorb, cl)

            write(*,*) "Calculating..."
            call walltime(iwall1)
            call eri_calc_mo_quartet(env, ci, cj, ck, cl, eri_val, thresh_in=1.0e-13_dp, &
                                     omega_in=omega, rs_mode_in=rs_mode)
            call walltime(iwall2)
            if (iwall2 - iwall1 > 0) then
                write(*,"(a,i0,a)") " Calculation took wall clock time ", iwall2 - iwall1, " s"
            end if
            call print_val_units(" Two-electron integral (ij|kl):", eri_val)
        end do

    !---------------------------------------------------------------------------
    ! Option 4: Stream all 8-fold unique AO ERIs to AO2eint.txt
    !---------------------------------------------------------------------------
    else if (isel == 4) then
        npair_ao = int(nbasis, i8) * int(nbasis + 1, i8) / 2_i8
        nmax_eri = npair_ao * (npair_ao + 1_i8) / 2_i8
        write(*,*)
        write(*,"(a,i0,a,i0)") " Number of basis functions: ", nbasis, ", max 8-fold unique ERIs: ", nmax_eri
        if (nbasis > 150) then
            write(*,"(a)") " Note: Large basis set; a larger threshold (e.g. 1E-8) reduces file size."
        end if
        write(*,"(a)") " Input printing threshold in a.u. (omit |value| < threshold), e.g. 1E-10"
        write(*,"(a)") " Hint: Press ENTER for default (1.0E-10), or input ""q"" to return"
        read(*, "(a)") c200tmp
        c200tmp = adjustl(c200tmp)
        if (trim(c200tmp) == "q" .or. trim(c200tmp) == "Q") cycle
        if (len_trim(c200tmp) == 0) then
            prt_thresh = 1.0e-10_dp
        else
            read(c200tmp, *, iostat=ierr_io) prt_thresh
            if (ierr_io /= 0 .or. prt_thresh < 0.0_dp) then
                write(*,"(a)") " Error: Threshold must be a non-negative number!"
                cycle
            end if
        end if

        write(cthr, "(ES10.2E2)") prt_thresh
        write(*,"(a)") " Evaluating AO two-electron integrals (threshold = " // trim(adjustl(cthr)) // " a.u.)..."
        call walltime(iwall1)
        open(10, file="AO2eint.txt", status="replace")
        call eri_write_ao_txt(env, 10, prt_thresh, nwritten, omega_in=omega, rs_mode_in=rs_mode, show_prog_in=.true.)
        close(10)
        call walltime(iwall2)

        call format_op_str(rs_mode, omega, opstr)
        write(*,"(a,i0,a)") " Done! Calculation took wall clock time ", iwall2 - iwall1, " s"
        write(*,"(a,i0,a,i0,a)") " Exported ", nwritten, " / ", nmax_eri, " symmetry-unique ERIs to AO2eint.txt"
        write(*,"(a)") " Operator: " // trim(opstr)
        write(*,"(a)") " Columns 1-4: Basis indices i, j, k, l (canonical: i>=j, k>=l, ij>=kl)"
        write(*,"(a)") " Column 5:    Two-electron integral (ij|kl) in Chemist's notation (a.u.)"
        write(*,"(a)") " Note: (ij|kl) = (ji|kl) = (ij|lk) = (ji|lk) = (kl|ij) = (lk|ij)"
        write(*,"(a)") "               = (kl|ji) = (lk|ji)"

    else
        write(*,*) "Invalid option!"
    end if
end do

if (allocated(ci)) deallocate(ci, cj, D_mat)
if (allocated(ck)) deallocate(ck, cl)
if (allocated(J_cache)) deallocate(J_cache, K_cache)
call eri_free(env)

contains

    subroutine get_mo_vec(idx_mo, vec)
        integer, intent(in) :: idx_mo
        real(dp), intent(out) :: vec(nbasis)
        if (is_unres .and. idx_mo > nmo_a) then
            vec(1:nbasis) = CObasb(1:nbasis, idx_mo - nmo_a)
        else
            vec(1:nbasis) = CObasa(1:nbasis, idx_mo)
        end if
    end subroutine get_mo_vec

    subroutine print_orb_range_hint()
        write(*,*)
        if (is_unres) then
            write(*,"(a,i0,a,i0,a,i0,a)") " Note: Orbitals 1 - ", nmo_a, " are alpha, ", &
                nmo_a + 1, " - ", nmo_avail, " are beta"
        else if (wfntype == 0) then
            write(*,"(a,i0,a,i0,a)") " Note: Valid orbital indices: 1 - ", nmo_avail, &
                " (1 - ", nint(nelec / 2.0_dp), " are occupied)"
        else
            write(*,"(a,i0)") " Note: Valid orbital indices: 1 - ", nmo_avail
        end if
    end subroutine print_orb_range_hint

    subroutine format_op_str(mode, om, str_out)
        integer, intent(in) :: mode
        real(dp), intent(in) :: om
        character(len=*), intent(out) :: str_out
        character(len=32) :: com
        write(com, "(f12.4)") om
        if (mode == RS_LR) then
            str_out = "erf(omega*r12)/r12, omega=" // trim(adjustl(com)) // " Bohr^-1"
        else if (mode == RS_SR) then
            str_out = "erfc(omega*r12)/r12, omega=" // trim(adjustl(com)) // " Bohr^-1"
        else
            str_out = "1/r12"
        end if
    end subroutine format_op_str

    subroutine print_val_units(label, val)
        character(len=*), intent(in) :: label
        real(dp), intent(in) :: val
        write(*,"(a)") label
        if ((abs(val) >= 1.0e-4_dp .and. abs(val) < 1.0e5_dp) .or. val == 0.0_dp) then
            write(*,"(2x,f16.10,' a.u. (',f14.4,' kcal/mol)')") val, val * au2kcal
        else
            write(*,"(2x,ES19.10E3,' a.u. (',ES15.6E3,' kcal/mol)')") val, val * au2kcal
        end if
    end subroutine print_val_units

    logical function is_valid_range_str(s)
        character(len=*), intent(in) :: s
        integer :: ip, nlen, ibeg_tok, iend_tok, ihyp, ios, v1, v2
        character(len=1) :: ch
        character(len=80) :: tok

        nlen = len_trim(s)
        if (nlen == 0) then
            is_valid_range_str = .false.
            return
        end if
        do ip = 1, nlen
            ch = s(ip:ip)
            if (.not. ((ch >= '0' .and. ch <= '9') .or. ch == ',' .or. ch == '-' .or. ch == ' ')) then
                is_valid_range_str = .false.
                return
            end if
        end do

        is_valid_range_str = .true.
        ibeg_tok = 1
        do ip = 1, nlen + 1
            if (ip <= nlen) then
                if (s(ip:ip) /= ',') cycle
            end if
            iend_tok = ip - 1
            if (iend_tok < ibeg_tok) then
                is_valid_range_str = .false.
                return
            end if
            tok = adjustl(s(ibeg_tok:iend_tok))
            if (len_trim(tok) == 0) then
                is_valid_range_str = .false.
                return
            end if
            ihyp = index(tok, '-')
            if (ihyp == 0) then
                read(tok, *, iostat=ios) v1
                if (ios /= 0 .or. v1 < 1) then
                    is_valid_range_str = .false.
                    return
                end if
            else
                if (ihyp == 1 .or. ihyp == len_trim(tok) .or. index(tok(ihyp+1:), '-') > 0) then
                    is_valid_range_str = .false.
                    return
                end if
                read(tok(1:ihyp-1), *, iostat=ios) v1
                if (ios /= 0 .or. v1 < 1) then
                    is_valid_range_str = .false.
                    return
                end if
                read(tok(ihyp+1:len_trim(tok)), *, iostat=ios) v2
                if (ios /= 0 .or. v2 < v1) then
                    is_valid_range_str = .false.
                    return
                end if
            end if
            ibeg_tok = ip + 1
        end do
    end function is_valid_range_str

end subroutine show_orb2eint
