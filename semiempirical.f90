!!==============================================================================
!! Native AM1 Semi-Empirical NDDO SCF Engine for Multiwfn
!!
!! Implements closed-shell RHF and open-shell UHF single-point AM1 (Austin
!! Model 1) NDDO self-consistent field calculations in pure Fortran 2008
!! without touching Multiwfn global wavefunction state (defvar).
!!
!! Supported elements (s/sp valence Slater basis, standard published Dewar /
!! Stewart AM1 parameterizations):
!!   Core AM1-BCC elements (10): H, C, N, O, F, P, S, Cl, Br, I
!!   Extended AM1 s/sp elements: Li, Be, B, Na, Mg, Al, Si, K, Ca, Zn, Ga, Ge,
!!                               As, Se, Rb, Sr, In, Sn, Sb, Te, Cs, Ba, Hg,
!!                               Tl, Pb, Bi (and noble gases He, Ne, Ar, Kr, Xe)
!!
!! Key references:
!!   - M. J. S. Dewar, W. Thiel, J. Am. Chem. Soc. 99, 4899 (1977) [MNDO/NDDO]
!!   - M. J. S. Dewar et al., J. Am. Chem. Soc. 107, 3902 (1985) [AM1]
!!   - M. J. S. Dewar et al., J. Mol. Struct. THEOCHEM 180, 1 (1988) [F,Cl,Br,I]
!!   - M. J. S. Dewar, C. Jie, J. Mol. Struct. THEOCHEM 187, 1 (1989) [P]
!!   - M. J. S. Dewar, Y.-C. Yuan, Inorg. Chem. 29, 3881 (1990) [S]
!!   - J. J. P. Stewart, OpenMOPAC AM1 parameter tables
!!
!! Pure external subroutines (Fortran 2008 compliant, OpenMP safe).
!!==============================================================================


!!---- Master entry point for single-point AM1 NDDO SCF calculation (RHF/UHF).
!!     Inputs:
!!       natm          : Number of atoms
!!       eleidx(natm)  : Atomic numbers (Z)
!!       xyz_bohr(3,:) : Cartesian coordinates in Bohr
!!       chgnet        : Integer total net charge of the system
!!       mult_in       : Integer spin multiplicity (2S+1 >= 1; 1 = RHF, >1 = UHF)
!!       verbose       : Print SCF iteration log and energies if .true.
!!     Outputs:
!!       q_am1(natm)   : AM1 NDDO Mulliken/Coulson atomic charges
!!                       q_A = Z_core(A) - sum_{mu in A} P_{mu,mu}
!!       e_elec        : Electronic energy in eV
!!       e_core        : Core-core repulsion energy in eV
!!       e_tot         : Total SCF energy (e_elec + e_core) in eV
!!       niter_out     : Number of SCF iterations performed
!!       converged     : .true. if SCF converged to target thresholds
!!       ierr          : 0 = OK (converged)
!!                       1 = Unsupported element (no AM1 parameters)
!!                       2 = Invalid electron count or spin multiplicity
!!                       3 = Overlapping atoms (< 0.10 Angstrom)
!!                       4 = SCF did not converge within max iterations
!!                       5 = Matrix diagonalization failure
!!                       6 = Insufficient memory to allocate SCF matrices
subroutine am1_scf_core(natm, eleidx, xyz_bohr, chgnet, mult_in, verbose, &
                        q_am1, e_elec, e_core, e_tot, niter_out, converged, ierr)
!$ use omp_lib
implicit none
integer,intent(in) :: natm, eleidx(natm), chgnet, mult_in
real*8,intent(in) :: xyz_bohr(3, natm)
logical,intent(in) :: verbose
real*8,intent(out) :: q_am1(natm), e_elec, e_core, e_tot
integer,intent(out) :: niter_out, ierr
logical,intent(out) :: converged

! Physical constants (CODATA 2018, consistent with Multiwfn and OpenMOPAC)
real*8,parameter :: a0_ang = 0.529177210903D0
real*8,parameter :: ev_au  = 27.211386245988D0
integer,parameter :: max_iter = 400
integer*8,parameter :: max_w_incore = 64000000_8   ! 512 MB cap for precomputed 2e integrals
real*8,parameter :: tol_e = 1.0D-8
real*8,parameter :: tol_p = 1.0D-7

! Element parameter tables (Z = 1..107)
logical :: has_am1(107)
integer :: zcore(107), nqn(107), norb_ele(107)
real*8 :: uss(107), upp(107), betas(107), betap(107)
real*8 :: zs(107), zp(107), alp(107)
real*8 :: gss(107), gsp(107), gpp(107), gp2(107), hsp(107)
real*8 :: dd(107), qq(107), am(107), ad(107), aq(107)
real*8 :: g1(107, 4), g2(107, 4), g3(107, 4)

! Basis & pair indexing (64-bit offsets prevent int32 overflow on large systems)
integer :: i, j, mu, nu, z_i, z_j, norb, nelec, nalpha, nbeta, mult, dim_b
integer :: ni_p, nj_p, a, b, p_idx, ialloc, ndiis_max, ndiis_try, n_overlap, nthr, tid
integer*8 :: npair8, ipair8, total_w8, off_cur8, ntri, nstrict
integer,allocatable :: ao_start(:), ao_len(:), pair_i(:), pair_j(:)
integer*8,allocatable :: pair_off(:)
integer :: pair_idx(4, 4)
real*8 :: vec_bohr(3), r_bohr, r_ang, U4(4, 4)
real*8 :: sblk(4, 4), g_loc(10, 10), g_cart(10, 10), e_nn, gab
real*8 :: bi_vec(4), bj_vec(4), zc_i, zc_j
logical :: is_uhf, use_direct_2e

! Memory-optimized SCF arrays (only 4 norb x norb core matrices for RHF; packed-triangle DIIS)
real*8,allocatable :: Hcore(:,:), W_pair(:), H_diag_1c(:,:), H_thr(:,:,:), e_core_thr(:,:)
real*8,allocatable :: Pa(:,:), Pb(:,:), Fa(:,:), Fb(:,:), Ca(:,:), Cb(:,:)
real*8,allocatable :: eig_a(:), eig_b(:), q_best(:)
real*8,allocatable :: F_a_hist(:,:), E_a_hist(:,:), F_b_hist(:,:), E_b_hist(:,:)
integer :: iter, ndi_cur, info_diag, ndi_slot
real*8 :: e_elec_old, de, dp_rms, dp_rms_next, dp_sq, err_max, damp, shift_val, sum_pop
real*8 :: e_best, dp_best, vtmp, p_new, diff, norb_sq, tol_e_eff
character(len=28) :: str_e1, str_e2, str_e3
logical :: diis_ok, diis_ok_b, use_diis, show_large_prog

q_am1 = 0.0D0
e_elec = 0.0D0
e_core = 0.0D0
e_tot = 0.0D0
niter_out = 0
converged = .false.
ierr = 0

if (natm <= 0) then
    ierr = 2
    return
end if

! Single-atom or isolated monoatomic ion fast path: net charge sits on the atom
if (natm == 1) then
    q_am1(1) = dble(chgnet)
    converged = .true.
    ierr = 0
    return
end if

! Load AM1 parameters and derived multipole constants
call am1_load_params(has_am1, zcore, nqn, norb_ele, uss, upp, betas, betap, &
                     zs, zp, alp, gss, gsp, gpp, gp2, hsp, dd, qq, am, ad, aq, g1, g2, g3)

! Validate all elements have AM1 parameters
nelec = -chgnet
norb = 0
allocate(ao_start(natm), ao_len(natm), stat=ialloc)
if (ialloc /= 0) then
    ierr = 6
    return
end if
do i = 1, natm
    z_i = eleidx(i)
    if (z_i < 1 .or. z_i > 107) then
        ierr = 1
        deallocate(ao_start, ao_len)
        return
    end if
    if (.not. has_am1(z_i)) then
        ierr = 1
        deallocate(ao_start, ao_len)
        return
    end if
    ao_start(i) = norb + 1
    ao_len(i) = norb_ele(z_i)
    norb = norb + ao_len(i)
    nelec = nelec + zcore(z_i)
end do

! Validate electron count and spin multiplicity
mult = mult_in
if (mult < 1) then
    if (mod(nelec, 2) == 0) then
        mult = 1
    else
        mult = 2
    end if
end if
if (nelec < 0 .or. nelec > 2 * norb) then
    ierr = 2
    deallocate(ao_start, ao_len)
    return
end if
if (mod(nelec + (mult - 1), 2) /= 0) then
    ierr = 2
    deallocate(ao_start, ao_len)
    return
end if
nalpha = (nelec + (mult - 1)) / 2
nbeta  = (nelec - (mult - 1)) / 2
if (nalpha < 0 .or. nbeta < 0 .or. nalpha > norb .or. nbeta > norb) then
    ierr = 2
    deallocate(ao_start, ao_len)
    return
end if
is_uhf = (mult > 1)

! Symmetric local pair index map (a >= b => 1..10)
p_idx = 0
do a = 1, 4
    do b = 1, a
        p_idx = p_idx + 1
        pair_idx(a, b) = p_idx
        pair_idx(b, a) = p_idx
    end do
end do

! Check overlapping atoms (< 0.10 Angstrom) and compute 64-bit 2-center integral size
npair8 = (int(natm, 8) * int(natm - 1, 8)) / 2_8
total_w8 = 0_8
n_overlap = 0
!$omp parallel do default(shared) private(i, j, vec_bohr, r_bohr, ni_p, nj_p) &
!$omp reduction(+:total_w8, n_overlap) schedule(dynamic, 8)
do i = 1, natm - 1
    ni_p = (ao_len(i) * (ao_len(i) + 1)) / 2
    do j = i + 1, natm
        vec_bohr(:) = xyz_bohr(:, j) - xyz_bohr(:, i)
        r_bohr = sqrt(vec_bohr(1)*vec_bohr(1) + vec_bohr(2)*vec_bohr(2) + vec_bohr(3)*vec_bohr(3))
        if (r_bohr * a0_ang < 0.10D0) n_overlap = n_overlap + 1
        nj_p = (ao_len(j) * (ao_len(j) + 1)) / 2
        total_w8 = total_w8 + int(ni_p * nj_p, 8)
    end do
end do
!$omp end parallel do
if (n_overlap > 0) then
    ierr = 3
    deallocate(ao_start, ao_len)
    return
end if

! Choose in-core W_pair storage for small/medium systems, integral-direct for large systems
use_direct_2e = (total_w8 > max_w_incore)
if (.not. use_direct_2e) then
    allocate(pair_i(max(1_8, npair8)), pair_j(max(1_8, npair8)), pair_off(max(1_8, npair8)), &
             W_pair(max(1_8, total_w8)), stat=ialloc)
    if (ialloc /= 0) then
        if (allocated(pair_i)) deallocate(pair_i)
        if (allocated(pair_j)) deallocate(pair_j)
        if (allocated(pair_off)) deallocate(pair_off)
        if (allocated(W_pair)) deallocate(W_pair)
        use_direct_2e = .true.
    else
        ipair8 = 0_8
        off_cur8 = 1_8
        do i = 1, natm - 1
            ni_p = (ao_len(i) * (ao_len(i) + 1)) / 2
            do j = i + 1, natm
                ipair8 = ipair8 + 1_8
                pair_i(ipair8) = i
                pair_j(ipair8) = j
                pair_off(ipair8) = off_cur8
                nj_p = (ao_len(j) * (ao_len(j) + 1)) / 2
                off_cur8 = off_cur8 + int(ni_p * nj_p, 8)
            end do
        end do
    end if
end if

! Allocate Hcore and core SCF matrices with full OOM protection
if (is_uhf) then
    dim_b = norb
else
    dim_b = 1
end if
allocate(Hcore(norb, norb), Pa(norb, norb), Fa(norb, norb), Ca(norb, norb), &
         Pb(dim_b, dim_b), Fb(dim_b, dim_b), Cb(dim_b, dim_b), &
         eig_a(norb), eig_b(dim_b), q_best(natm), H_diag_1c(10, natm), stat=ialloc)
if (ialloc /= 0) then
    if (allocated(Hcore)) deallocate(Hcore)
    if (allocated(Pa)) deallocate(Pa)
    if (allocated(Fa)) deallocate(Fa)
    if (allocated(Ca)) deallocate(Ca)
    if (allocated(Pb)) deallocate(Pb)
    if (allocated(Fb)) deallocate(Fb)
    if (allocated(Cb)) deallocate(Cb)
    if (allocated(eig_a)) deallocate(eig_a)
    if (allocated(eig_b)) deallocate(eig_b)
    if (allocated(q_best)) deallocate(q_best)
    if (allocated(H_diag_1c)) deallocate(H_diag_1c)
    if (allocated(W_pair)) deallocate(W_pair)
    if (allocated(pair_i)) deallocate(pair_i)
    if (allocated(pair_j)) deallocate(pair_j)
    if (allocated(pair_off)) deallocate(pair_off)
    deallocate(ao_start, ao_len)
    ierr = 6
    return
end if

! Allocate packed-triangle DIIS history (adaptive depth with graceful memory fallback)
ntri = (int(norb, 8) * int(norb + 1, 8)) / 2_8
nstrict = max(1_8, (int(norb, 8) * int(norb - 1, 8)) / 2_8)
if (norb <= 2500) then
    ndiis_try = 8
else if (norb <= 5000) then
    ndiis_try = 6
else if (norb <= 9000) then
    ndiis_try = 5
else
    ndiis_try = 4
end if
ndiis_max = 0
do while (ndiis_try >= 2)
    if (is_uhf) then
        allocate(F_a_hist(ntri, ndiis_try), E_a_hist(nstrict, ndiis_try), &
                 F_b_hist(ntri, ndiis_try), E_b_hist(nstrict, ndiis_try), stat=ialloc)
    else
        allocate(F_a_hist(ntri, ndiis_try), E_a_hist(nstrict, ndiis_try), stat=ialloc)
    end if
    if (ialloc == 0) then
        ndiis_max = ndiis_try
        exit
    end if
    if (allocated(F_a_hist)) deallocate(F_a_hist)
    if (allocated(E_a_hist)) deallocate(E_a_hist)
    if (allocated(F_b_hist)) deallocate(F_b_hist)
    if (allocated(E_b_hist)) deallocate(E_b_hist)
    ndiis_try = ndiis_try - 1
end do

show_large_prog = (.not. verbose .and. norb >= 3000)
if (show_large_prog) then
    if (use_direct_2e) then
        write(*,"(' Note: Large system (',i0,' atoms, ',i0,' valence orbitals); using integral-direct AM1 SCF...')") natm, norb
    else
        write(*,"(' Note: Large system (',i0,' atoms, ',i0,' valence orbitals); running AM1 SCF...')") natm, norb
    end if
    flush(6)
end if

Hcore = 0.0D0
H_diag_1c = 0.0D0
e_core = 0.0D0

! One-center diagonal core energies U_ss, U_pp
do i = 1, natm
    z_i = eleidx(i)
    mu = ao_start(i)
    Hcore(mu, mu) = uss(z_i)
    if (ao_len(i) == 4) then
        Hcore(mu + 1, mu + 1) = upp(z_i)
        Hcore(mu + 2, mu + 2) = upp(z_i)
        Hcore(mu + 3, mu + 3) = upp(z_i)
    end if
end do

! Build two-center resonance integrals, electron-core attractions, 2e integrals, and core-core repulsion.
! Use explicit per-thread accumulation buffers instead of OpenMP array reduction for full
! compatibility with older Intel Fortran compilers (e.g. ifort 19.0 on Linux).
nthr = 1
!$ nthr = max(1, omp_get_max_threads())
allocate(H_thr(10, natm, nthr), e_core_thr(8, nthr), stat=ialloc)
if (ialloc /= 0) then
    if (allocated(H_thr)) deallocate(H_thr)
    if (allocated(e_core_thr)) deallocate(e_core_thr)
    deallocate(ao_start, ao_len, Hcore, Pa, Pb, Fa, Fb, Ca, Cb, eig_a, eig_b, q_best, H_diag_1c)
    if (allocated(W_pair)) deallocate(W_pair)
    if (allocated(pair_i)) deallocate(pair_i)
    if (allocated(pair_j)) deallocate(pair_j)
    if (allocated(pair_off)) deallocate(pair_off)
    if (allocated(F_a_hist)) deallocate(F_a_hist)
    if (allocated(E_a_hist)) deallocate(E_a_hist)
    if (allocated(F_b_hist)) deallocate(F_b_hist)
    if (allocated(E_b_hist)) deallocate(E_b_hist)
    ierr = 6
    return
end if
H_thr = 0.0D0
e_core_thr = 0.0D0

if (.not. use_direct_2e) then
    !$omp parallel default(shared) &
    !$omp private(tid, ipair8, i, j, z_i, z_j, vec_bohr, r_bohr, r_ang, U4, sblk, g_loc, g_cart, &
    !$omp         bi_vec, bj_vec, a, b, mu, nu, ni_p, nj_p, off_cur8, zc_i, zc_j, gab, e_nn)
    tid = 1
    !$ tid = omp_get_thread_num() + 1
    !$omp do schedule(dynamic, 32)
    do ipair8 = 1_8, npair8
        i = pair_i(ipair8)
        j = pair_j(ipair8)
        z_i = eleidx(i)
        z_j = eleidx(j)
        vec_bohr(:) = xyz_bohr(:, j) - xyz_bohr(:, i)
        r_bohr = sqrt(vec_bohr(1)*vec_bohr(1) + vec_bohr(2)*vec_bohr(2) + vec_bohr(3)*vec_bohr(3))
        r_ang = r_bohr * a0_ang

        call am1_build_local_frame(vec_bohr, U4)

        ! Resonance integral H_mu,nu = 0.5 * (beta_mu + beta_nu) * S_mu,nu (zero beyond 40 Bohr)
        if (r_bohr <= 40.0D0) then
            call am1_pair_overlap(z_i, z_j, nqn, norb_ele, zs, zp, r_bohr, U4, sblk)
            bi_vec(1) = 0.5D0 * betas(z_i)
            bi_vec(2:4) = 0.5D0 * betap(z_i)
            bj_vec(1) = 0.5D0 * betas(z_j)
            bj_vec(2:4) = 0.5D0 * betap(z_j)
            do a = 1, ao_len(i)
                mu = ao_start(i) + a - 1
                do b = 1, ao_len(j)
                    nu = ao_start(j) + b - 1
                    Hcore(mu, nu) = (bi_vec(a) + bj_vec(b)) * sblk(a, b)
                    Hcore(nu, mu) = Hcore(mu, nu)
                end do
            end do
        end if

        ! Dewar-Thiel 2-center 2-electron integrals in local frame -> rotated Cartesian frame
        call am1_pair_2e_local(z_i, z_j, r_bohr, norb_ele, dd, qq, am, ad, aq, ev_au, g_loc)
        call am1_pair_2e_rotate(ao_len(i), ao_len(j), U4, g_loc, g_cart)

        ni_p = (ao_len(i) * (ao_len(i) + 1)) / 2
        nj_p = (ao_len(j) * (ao_len(j) + 1)) / 2
        off_cur8 = pair_off(ipair8)
        do a = 1, ni_p
            do b = 1, nj_p
                W_pair(off_cur8 + int((a - 1) * nj_p + (b - 1), 8)) = g_cart(a, b)
            end do
        end do

        ! Electron-core attraction accumulated into lock-free thread-local buffer H_thr
        zc_i = dble(zcore(z_i))
        zc_j = dble(zcore(z_j))
        do a = 1, ni_p
            H_thr(a, i, tid) = H_thr(a, i, tid) - zc_j * g_cart(a, 1)
        end do
        do b = 1, nj_p
            H_thr(b, j, tid) = H_thr(b, j, tid) - zc_i * g_cart(1, b)
        end do

        ! AM1 core-core repulsion energy
        gab = g_loc(1, 1)
        call am1_pair_core_rep(z_i, z_j, r_ang, zcore, alp, g1, g2, g3, gab, e_nn)
        e_core_thr(1, tid) = e_core_thr(1, tid) + e_nn
    end do
    !$omp end do
    !$omp end parallel
else
    !$omp parallel default(shared) &
    !$omp private(tid, i, j, z_i, z_j, vec_bohr, r_bohr, r_ang, U4, sblk, g_loc, g_cart, &
    !$omp         bi_vec, bj_vec, a, b, mu, nu, ni_p, nj_p, zc_i, zc_j, gab, e_nn)
    tid = 1
    !$ tid = omp_get_thread_num() + 1
    !$omp do schedule(dynamic, 4)
    do i = 1, natm - 1
        z_i = eleidx(i)
        ni_p = (ao_len(i) * (ao_len(i) + 1)) / 2
        zc_i = dble(zcore(z_i))
        bi_vec(1) = 0.5D0 * betas(z_i)
        bi_vec(2:4) = 0.5D0 * betap(z_i)
        do j = i + 1, natm
            z_j = eleidx(j)
            nj_p = (ao_len(j) * (ao_len(j) + 1)) / 2
            zc_j = dble(zcore(z_j))
            vec_bohr(:) = xyz_bohr(:, j) - xyz_bohr(:, i)
            r_bohr = sqrt(vec_bohr(1)*vec_bohr(1) + vec_bohr(2)*vec_bohr(2) + vec_bohr(3)*vec_bohr(3))
            r_ang = r_bohr * a0_ang

            call am1_build_local_frame(vec_bohr, U4)

            if (r_bohr <= 40.0D0) then
                call am1_pair_overlap(z_i, z_j, nqn, norb_ele, zs, zp, r_bohr, U4, sblk)
                bj_vec(1) = 0.5D0 * betas(z_j)
                bj_vec(2:4) = 0.5D0 * betap(z_j)
                do a = 1, ao_len(i)
                    mu = ao_start(i) + a - 1
                    do b = 1, ao_len(j)
                        nu = ao_start(j) + b - 1
                        Hcore(mu, nu) = (bi_vec(a) + bj_vec(b)) * sblk(a, b)
                        Hcore(nu, mu) = Hcore(mu, nu)
                    end do
                end do
            end if

            call am1_pair_2e_local(z_i, z_j, r_bohr, norb_ele, dd, qq, am, ad, aq, ev_au, g_loc)
            call am1_pair_2e_rotate(ao_len(i), ao_len(j), U4, g_loc, g_cart)

            do a = 1, ni_p
                H_thr(a, i, tid) = H_thr(a, i, tid) - zc_j * g_cart(a, 1)
            end do
            do b = 1, nj_p
                H_thr(b, j, tid) = H_thr(b, j, tid) - zc_i * g_cart(1, b)
            end do

            gab = g_loc(1, 1)
            call am1_pair_core_rep(z_i, z_j, r_ang, zcore, alp, g1, g2, g3, gab, e_nn)
            e_core_thr(1, tid) = e_core_thr(1, tid) + e_nn
        end do
    end do
    !$omp end do
    !$omp end parallel
end if

do tid = 1, nthr
    e_core = e_core + e_core_thr(1, tid)
    do i = 1, natm
        do a = 1, 10
            H_diag_1c(a, i) = H_diag_1c(a, i) + H_thr(a, i, tid)
        end do
    end do
end do
deallocate(H_thr, e_core_thr)

! Add accumulated electron-core attraction to one-center blocks of Hcore
do i = 1, natm
    p_idx = 0
    do a = 1, ao_len(i)
        mu = ao_start(i) + a - 1
        do b = 1, a
            nu = ao_start(i) + b - 1
            p_idx = p_idx + 1
            Hcore(mu, nu) = Hcore(mu, nu) + H_diag_1c(p_idx, i)
            if (mu /= nu) Hcore(nu, mu) = Hcore(mu, nu)
        end do
    end do
end do
deallocate(H_diag_1c)

! Construct diagonal initial guess density matrix
call am1_initial_density(natm, norb, dim_b, ao_start, ao_len, eleidx, zcore, nalpha, nbeta, is_uhf, Pa, Pb)

e_elec_old = 0.0D0
dp_best = 1.0D30
e_best = 0.0D0
dp_rms_next = 1.0D0
norb_sq = dble(norb) * dble(norb)
do i = 1, natm
    sum_pop = 0.0D0
    do a = 1, ao_len(i)
        mu = ao_start(i) + a - 1
        if (is_uhf) then
            sum_pop = sum_pop + Pa(mu, mu) + Pb(mu, mu)
        else
            sum_pop = sum_pop + 2.0D0 * Pa(mu, mu)
        end if
    end do
    q_best(i) = dble(zcore(eleidx(i))) - sum_pop
end do
ndi_cur = 0
ndi_slot = 0
use_diis = (ndiis_max >= 2)
shift_val = 0.0D0

if (verbose) then
    if (is_uhf) then
        write(*,"(/,' AM1 UHF SCF (norb=',i0,', nalpha=',i0,', nbeta=',i0,', mult=',i0,'):')") &
              norb, nalpha, nbeta, mult
    else
        write(*,"(/,' AM1 RHF SCF (norb=',i0,', nelec=',i0,', mult=1):')") norb, nelec
    end if
    write(*,"(' Convergence criteria: dE < ',es7.1,' eV, RMS(dP) < ',es7.1,', max|FP-PF| < ',es7.1)") &
          tol_e, tol_p, 1.0D-5
    write(*,"(a4,a19,a17,3a12)") "Iter", "E_elec (eV)", "E_tot (eV)", "dE (eV)", "RMS(dP)", "max|FP-PF|"
end if

do iter = 1, max_iter
    ! Build Fock matrix (Fa, and Fb for UHF)
    if (.not. use_direct_2e) then
        call am1_build_fock(natm, norb, dim_b, ao_start, ao_len, eleidx, Hcore, &
                            gss, gsp, gpp, gp2, hsp, npair8, pair_i, pair_j, pair_off, W_pair, &
                            Pa, Pb, Fa, Fb, is_uhf)
    else
        call am1_build_fock_direct(natm, norb, dim_b, ao_start, ao_len, eleidx, xyz_bohr, Hcore, &
                                   norb_ele, dd, qq, am, ad, aq, gss, gsp, gpp, gp2, hsp, &
                                   Pa, Pb, Fa, Fb, is_uhf)
    end if

    ! Compute electronic energy (OpenMP parallel, zero temporary arrays)
    e_elec = 0.0D0
    if (.not. is_uhf) then
        !$omp parallel do default(shared) private(nu, mu) reduction(+:e_elec)
        do nu = 1, norb
            do mu = 1, norb
                e_elec = e_elec + Pa(mu, nu) * (Hcore(mu, nu) + Fa(mu, nu))
            end do
        end do
        !$omp end parallel do
        ! Since Pa = P_tot/2 for RHF, sum(Pa*(H+F)) = 0.5*sum(P_tot*(H+F))
    else
        !$omp parallel do default(shared) private(nu, mu) reduction(+:e_elec)
        do nu = 1, norb
            do mu = 1, norb
                e_elec = e_elec + 0.5D0 * (Pa(mu, nu) * (Hcore(mu, nu) + Fa(mu, nu)) + &
                                           Pb(mu, nu) * (Hcore(mu, nu) + Fb(mu, nu)))
            end do
        end do
        !$omp end parallel do
    end if

    ! Commutator error matrix e = F*P - P*F computed IN-PLACE in Ca (and Cb for UHF)
    call dgemm('N', 'N', norb, norb, norb, 1.0D0, Fa, norb, Pa, norb, 0.0D0, Ca, norb)
    err_max = 0.0D0
    !$omp parallel do default(shared) private(j, i, vtmp) reduction(max:err_max) schedule(dynamic, 32)
    do j = 1, norb
        Ca(j, j) = 0.0D0
        do i = 1, j - 1
            vtmp = Ca(i, j) - Ca(j, i)
            Ca(i, j) = vtmp
            Ca(j, i) = -vtmp
            if (abs(vtmp) > err_max) err_max = abs(vtmp)
        end do
    end do
    !$omp end parallel do
    if (is_uhf) then
        call dgemm('N', 'N', norb, norb, norb, 1.0D0, Fb, norb, Pb, norb, 0.0D0, Cb, norb)
        !$omp parallel do default(shared) private(j, i, vtmp) reduction(max:err_max) schedule(dynamic, 32)
        do j = 1, norb
            Cb(j, j) = 0.0D0
            do i = 1, j - 1
                vtmp = Cb(i, j) - Cb(j, i)
                Cb(i, j) = vtmp
                Cb(j, i) = -vtmp
                if (abs(vtmp) > err_max) err_max = abs(vtmp)
            end do
        end do
        !$omp end parallel do
    end if

    if (iter == 1) then
        de = 1.0D0
        dp_rms = 1.0D0
    else
        de = abs(e_elec - e_elec_old)
        dp_rms = dp_rms_next
    end if

    if (iter > 1 .and. dp_rms < dp_best) then
        dp_best = dp_rms
        e_best = e_elec
        do i = 1, natm
            sum_pop = 0.0D0
            do a = 1, ao_len(i)
                mu = ao_start(i) + a - 1
                if (is_uhf) then
                    sum_pop = sum_pop + Pa(mu, mu) + Pb(mu, mu)
                else
                    sum_pop = sum_pop + 2.0D0 * Pa(mu, mu)
                end if
            end do
            q_best(i) = dble(zcore(eleidx(i))) - sum_pop
        end do
    end if

    ! Relative floor prevents double-precision summation noise from stalling huge systems
    tol_e_eff = max(tol_e, 1.0D-13 * abs(e_elec))

    if (verbose .and. (iter <= 20 .or. mod(iter, 10) == 0 .or. &
                       (iter > 1 .and. de < tol_e_eff .and. dp_rms < tol_p))) then
        write(*,"(i4,f19.6,f17.6,3es12.4)") iter, e_elec, e_elec + e_core, de, dp_rms, err_max
        flush(6)
    else if (show_large_prog) then
        write(str_e1, "(f24.6)") e_elec + e_core
        write(*,"('   AM1 SCF cycle',i4,': E_tot = ',a,' eV,  dE =',es10.2,',  RMS(dP) =',es10.2)") &
              iter, trim(adjustl(str_e1)), de, dp_rms
        flush(6)
    end if

    if (iter > 2 .and. de < tol_e_eff .and. dp_rms < tol_p .and. err_max < 1.0D-5) then
        converged = .true.
        niter_out = iter
        exit
    end if
    ! Slightly looser commutator check if energy & density are tightly converged
    if (iter > 5 .and. de < max(1.0D-10, 1.0D-13 * abs(e_elec)) .and. dp_rms < 1.0D-8 .and. err_max < 1.0D-4) then
        converged = .true.
        niter_out = iter
        exit
    end if

    ! Adaptive fallback to level-shifted damped SCF if DIIS stalls past iteration 120
    if (iter == 120 .and. dp_rms > 1.0D-4) then
        use_diis = .false.
        shift_val = 2.0D0
        ndi_cur = 0
        ndi_slot = 0
    else if (iter == 240 .and. dp_rms > 1.0D-4 .and. ndiis_max >= 2) then
        use_diis = .true.
        shift_val = 0.5D0
        ndi_cur = 0
        ndi_slot = 0
    end if

    ! Store packed-triangle DIIS history (starting at iter >= 2 so an initial
    ! scalar-multiple-of-identity guess P_init = c*I with [F,P]=0 cannot poison DIIS)
    if (use_diis .and. ndiis_max >= 2 .and. iter >= 2) then
        ndi_slot = mod(ndi_slot, ndiis_max) + 1
        ndi_cur = min(ndi_cur + 1, ndiis_max)
        call am1_diis_pack(norb, ntri, nstrict, Fa, Ca, F_a_hist(:, ndi_slot), E_a_hist(:, ndi_slot))
        if (is_uhf) then
            call am1_diis_pack(norb, ntri, nstrict, Fb, Cb, F_b_hist(:, ndi_slot), E_b_hist(:, ndi_slot))
        end if
        if (ndi_cur >= 2) then
            call am1_diis_extrap_packed(norb, ntri, nstrict, ndiis_max, ndi_cur, F_a_hist, E_a_hist, Fa, diis_ok)
            if (.not. diis_ok) then
                ndi_cur = 1
                ndi_slot = 1
                call am1_diis_pack(norb, ntri, nstrict, Fa, Ca, F_a_hist(:, 1), E_a_hist(:, 1))
                if (is_uhf) then
                    call am1_diis_pack(norb, ntri, nstrict, Fb, Cb, F_b_hist(:, 1), E_b_hist(:, 1))
                end if
            else if (is_uhf) then
                call am1_diis_extrap_packed(norb, ntri, nstrict, ndiis_max, ndi_cur, F_b_hist, E_b_hist, Fb, diis_ok_b)
                if (.not. diis_ok_b) then
                    if (ndi_slot /= 1) then
                        F_a_hist(:, 1) = F_a_hist(:, ndi_slot)
                        E_a_hist(:, 1) = E_a_hist(:, ndi_slot)
                    end if
                    ndi_cur = 1
                    ndi_slot = 1
                    call am1_diis_pack(norb, ntri, nstrict, Fb, Cb, F_b_hist(:, 1), E_b_hist(:, 1))
                end if
            end if
        end if
    end if

    ! Apply virtual-orbital level shift if active (F' = F + shift * (I - P_occ))
    if (shift_val > 0.0D0 .and. iter > 1) then
        !$omp parallel do default(shared) private(nu, mu)
        do nu = 1, norb
            do mu = 1, norb
                Fa(mu, nu) = Fa(mu, nu) - shift_val * Pa(mu, nu)
            end do
            Fa(nu, nu) = Fa(nu, nu) + shift_val
        end do
        !$omp end parallel do
        if (is_uhf) then
            !$omp parallel do default(shared) private(nu, mu)
            do nu = 1, norb
                do mu = 1, norb
                    Fb(mu, nu) = Fb(mu, nu) - shift_val * Pb(mu, nu)
                end do
                Fb(nu, nu) = Fb(nu, nu) + shift_val
            end do
            !$omp end parallel do
        end if
    end if

    ! Diagonalize Fock matrix Fa -> (eig_a, Ca) directly without extra F_work copy
    call am1_diag_sym(norb, Fa, eig_a, Ca, info_diag)
    if (info_diag /= 0) then
        ierr = 5
        exit
    end if
    if (is_uhf) then
        call am1_diag_sym(norb, Fb, eig_b, Cb, info_diag)
        if (info_diag /= 0) then
            ierr = 5
            exit
        end if
    end if

    e_elec_old = e_elec

    ! Build new density matrix P_alpha = C_occ * C_occ^T directly into Fa via DSYRK
    if (nalpha > 0) then
        call dsyrk('U', 'N', norb, nalpha, 1.0D0, Ca, norb, 0.0D0, Fa, norb)
        !$omp parallel do default(shared) private(j, i) schedule(dynamic, 32)
        do j = 1, norb
            do i = 1, j - 1
                Fa(j, i) = Fa(i, j)
            end do
        end do
        !$omp end parallel do
    else
        Fa = 0.0D0
    end if
    if (is_uhf) then
        if (nbeta > 0) then
            call dsyrk('U', 'N', norb, nbeta, 1.0D0, Cb, norb, 0.0D0, Fb, norb)
            !$omp parallel do default(shared) private(j, i) schedule(dynamic, 32)
            do j = 1, norb
                do i = 1, j - 1
                    Fb(j, i) = Fb(i, j)
                end do
            end do
            !$omp end parallel do
        else
            Fb = 0.0D0
        end if
    end if

    ! Fused damping, RMS(dP) calculation, and in-place density update (eliminates Pa_old/Pb_old)
    if (iter <= 2) then
        damp = 0.5D0
    else if (.not. use_diis) then
        damp = 0.65D0
    else
        damp = 0.0D0
    end if
    dp_sq = 0.0D0
    if (.not. is_uhf) then
        !$omp parallel do default(shared) private(nu, mu, p_new, diff) reduction(+:dp_sq)
        do nu = 1, norb
            do mu = 1, norb
                p_new = (1.0D0 - damp) * Fa(mu, nu) + damp * Pa(mu, nu)
                diff = p_new - Pa(mu, nu)
                dp_sq = dp_sq + diff * diff
                Pa(mu, nu) = p_new
            end do
        end do
        !$omp end parallel do
        dp_rms_next = sqrt(4.0D0 * dp_sq / norb_sq)
    else
        !$omp parallel do default(shared) private(nu, mu, p_new, diff) reduction(+:dp_sq)
        do nu = 1, norb
            do mu = 1, norb
                p_new = (1.0D0 - damp) * Fa(mu, nu) + damp * Pa(mu, nu)
                diff = p_new - Pa(mu, nu)
                dp_sq = dp_sq + diff * diff
                Pa(mu, nu) = p_new
                p_new = (1.0D0 - damp) * Fb(mu, nu) + damp * Pb(mu, nu)
                diff = p_new - Pb(mu, nu)
                dp_sq = dp_sq + diff * diff
                Pb(mu, nu) = p_new
            end do
        end do
        !$omp end parallel do
        dp_rms_next = sqrt(dp_sq / norb_sq)
    end if
end do

if (.not. converged .and. ierr == 0) then
    niter_out = max_iter
    ierr = 4
    q_am1(:) = q_best(:)
    e_elec = e_best
else
    ! Compute AM1 NDDO Mulliken/Coulson atomic charges: q_A = Z_core(A) - sum_{mu in A} P_tot(mu,mu)
    do i = 1, natm
        sum_pop = 0.0D0
        do a = 1, ao_len(i)
            mu = ao_start(i) + a - 1
            if (is_uhf) then
                sum_pop = sum_pop + Pa(mu, mu) + Pb(mu, mu)
            else
                sum_pop = sum_pop + 2.0D0 * Pa(mu, mu)
            end if
        end do
        q_am1(i) = dble(zcore(eleidx(i))) - sum_pop
    end do
end if

e_tot = e_elec + e_core

if (verbose) then
    if (converged) then
        write(str_e1, "(f24.6)") e_tot
        write(str_e2, "(f24.6)") e_elec
        write(str_e3, "(f24.6)") e_core
        write(*,"(' AM1 SCF converged in ',i0,' cycles. Total energy = ',a,' eV')") niter_out, trim(adjustl(str_e1))
        write(*,"('   E_elec = ',a,' eV,  E_core = ',a,' eV')") trim(adjustl(str_e2)), trim(adjustl(str_e3))
    else
        write(*,"(' WARNING: AM1 SCF did not converge in ',i0,' cycles (best RMS dP = ',es10.3,').')") &
              niter_out, dp_best
    end if
end if

deallocate(ao_start, ao_len, Hcore, Pa, Pb, Fa, Fb, Ca, Cb, eig_a, eig_b, q_best)
if (allocated(W_pair)) deallocate(W_pair)
if (allocated(pair_i)) deallocate(pair_i)
if (allocated(pair_j)) deallocate(pair_j)
if (allocated(pair_off)) deallocate(pair_off)
if (allocated(F_a_hist)) deallocate(F_a_hist)
if (allocated(E_a_hist)) deallocate(E_a_hist)
if (allocated(F_b_hist)) deallocate(F_b_hist)
if (allocated(E_b_hist)) deallocate(E_b_hist)
end subroutine


!!---- Load published AM1 (Austin Model 1) element parameters and compute
!!     derived Dewar-Thiel multipole separations (dd, qq) and Klopman-Ohno
!!     additive reciprocal parameters (am, ad, aq) in atomic units.
subroutine am1_load_params(has_am1, zcore, nqn, norb_ele, uss, upp, betas, betap, &
                           zs, zp, alp, gss, gsp, gpp, gp2, hsp, dd, qq, am, ad, aq, g1, g2, g3)
implicit none
logical,intent(out) :: has_am1(107)
integer,intent(out) :: zcore(107), nqn(107), norb_ele(107)
real*8,intent(out) :: uss(107), upp(107), betas(107), betap(107)
real*8,intent(out) :: zs(107), zp(107), alp(107)
real*8,intent(out) :: gss(107), gsp(107), gpp(107), gp2(107), hsp(107)
real*8,intent(out) :: dd(107), qq(107), am(107), ad(107), aq(107)
real*8,intent(out) :: g1(107, 4), g2(107, 4), g3(107, 4)

real*8,parameter :: ev_au = 27.211386245988D0
integer :: i, j
real*8 :: qn, hpp_eff, hsp_eff, d1, d2, d3, df, f1, f2, q1, q2, q3, qf, g1_v, g2_v

has_am1 = .false.
zcore = 0; nqn = 0; norb_ele = 0
uss = 0.0D0; upp = 0.0D0; betas = 0.0D0; betap = 0.0D0
zs = 0.0D0; zp = 0.0D0; alp = 0.0D0
gss = 0.0D0; gsp = 0.0D0; gpp = 0.0D0; gp2 = 0.0D0; hsp = 0.0D0
dd = 0.0D0; qq = 0.0D0; am = 1.0D0; ad = 1.0D0; aq = 1.0D0
g1 = 0.0D0; g2 = 0.0D0; g3 = 0.0D0

! ---- Z = 1: Hydrogen (Dewar et al., JACS 107, 3902, 1985) ----
has_am1(1) = .true.; zcore(1) = 1; nqn(1) = 1; norb_ele(1) = 1
uss(1) = -11.3964270D0; betas(1) = -6.1737870D0; zs(1) = 1.1880780D0
alp(1) = 2.8823240D0; gss(1) = 12.8480000D0
g1(1,1) =  0.1227960D0; g2(1,1) = 5.0000000D0; g3(1,1) = 1.2000000D0
g1(1,2) =  0.0050900D0; g2(1,2) = 5.0000000D0; g3(1,2) = 1.8000000D0
g1(1,3) = -0.0183360D0; g2(1,3) = 2.0000000D0; g3(1,3) = 2.1000000D0

! ---- Z = 2: Helium ----
has_am1(2) = .true.; zcore(2) = 2; nqn(2) = 1; norb_ele(2) = 1
uss(2) = -35.2271054D0; betas(2) = -17.5188861D0; zs(2) = 2.1956103D0
alp(2) = 5.7797256D0; gss(2) = 8.2914834D0
g1(2,1) = 0.2060365D0; g2(2,1) = 1.0637861D0; g3(2,1) = 0.4997820D0

! ---- Z = 3: Lithium ----
has_am1(3) = .true.; zcore(3) = 1; nqn(3) = 2; norb_ele(3) = 4
uss(3) = -4.9384384D0; upp(3) = -3.0959064D0; betas(3) = -1.4598822D0; betap(3) = -1.5278541D0
zs(3) = 0.7973487D0; zp(3) = 0.9045583D0; alp(3) = 1.5522111D0
gss(3) = 5.3999239D0; gsp(3) = 8.9521838D0; gpp(3) = 4.4594975D0; gp2(3) = 10.0000285D0; hsp(3) = 0.3999650D0

! ---- Z = 4: Beryllium ----
has_am1(4) = .true.; zcore(4) = 2; nqn(4) = 2; norb_ele(4) = 4
uss(4) = -17.1528584D0; upp(4) = -14.6296419D0; betas(4) = -4.4963564D0; betap(4) = -2.6466323D0
zs(4) = 0.7425237D0; zp(4) = 0.8080499D0; alp(4) = 0.4979614D0
gss(4) = 7.5260764D0; gsp(4) = 8.5518975D0; gpp(4) = 1.0247326D0; gp2(4) = 9.3833365D0; hsp(4) = 0.3996483D0

! ---- Z = 5: Boron (Dewar et al., Organometallics 7, 513, 1988) ----
has_am1(5) = .true.; zcore(5) = 3; nqn(5) = 2; norb_ele(5) = 4
uss(5) = -34.492870D0; upp(5) = -22.631525D0; betas(5) = -9.599114D0; betap(5) = -6.273757D0
zs(5) = 1.611709D0; zp(5) = 1.555385D0; alp(5) = 2.446909D0
gss(5) = 10.590000D0; gsp(5) = 9.560000D0; gpp(5) = 8.860000D0; gp2(5) = 7.860000D0; hsp(5) = 1.810000D0
g1(5,1) =  0.182613D0; g2(5,1) = 6.000000D0; g3(5,1) = 0.727592D0
g1(5,2) =  0.118587D0; g2(5,2) = 6.000000D0; g3(5,2) = 1.466639D0
g1(5,3) = -0.073280D0; g2(5,3) = 5.000000D0; g3(5,3) = 1.570975D0

! ---- Z = 6: Carbon (Dewar et al., JACS 107, 3902, 1985) ----
has_am1(6) = .true.; zcore(6) = 4; nqn(6) = 2; norb_ele(6) = 4
uss(6) = -52.0286580D0; upp(6) = -39.6142390D0; betas(6) = -15.7157830D0; betap(6) = -7.7192830D0
zs(6) = 1.8086650D0; zp(6) = 1.6851160D0; alp(6) = 2.6482740D0
gss(6) = 12.2300000D0; gsp(6) = 11.4700000D0; gpp(6) = 11.0800000D0; gp2(6) = 9.8400000D0; hsp(6) = 2.4300000D0
g1(6,1) =  0.0113550D0; g2(6,1) = 5.0000000D0; g3(6,1) = 1.6000000D0
g1(6,2) =  0.0459240D0; g2(6,2) = 5.0000000D0; g3(6,2) = 1.8500000D0
g1(6,3) = -0.0200610D0; g2(6,3) = 5.0000000D0; g3(6,3) = 2.0500000D0
g1(6,4) = -0.0012600D0; g2(6,4) = 5.0000000D0; g3(6,4) = 2.6500000D0

! ---- Z = 7: Nitrogen (Dewar et al., JACS 107, 3902, 1985) ----
has_am1(7) = .true.; zcore(7) = 5; nqn(7) = 2; norb_ele(7) = 4
uss(7) = -71.8600000D0; upp(7) = -57.1675810D0; betas(7) = -20.2991100D0; betap(7) = -18.2386660D0
zs(7) = 2.3154100D0; zp(7) = 2.1579400D0; alp(7) = 2.9472860D0
gss(7) = 13.5900000D0; gsp(7) = 12.6600000D0; gpp(7) = 12.9800000D0; gp2(7) = 11.5900000D0; hsp(7) = 3.1400000D0
g1(7,1) =  0.0252510D0; g2(7,1) = 5.0000000D0; g3(7,1) = 1.5000000D0
g1(7,2) =  0.0289530D0; g2(7,2) = 5.0000000D0; g3(7,2) = 2.1000000D0
g1(7,3) = -0.0058060D0; g2(7,3) = 2.0000000D0; g3(7,3) = 2.4000000D0

! ---- Z = 8: Oxygen (Dewar et al., JACS 107, 3902, 1985) ----
has_am1(8) = .true.; zcore(8) = 6; nqn(8) = 2; norb_ele(8) = 4
uss(8) = -97.8300000D0; upp(8) = -78.2623800D0; betas(8) = -29.2727730D0; betap(8) = -29.2727730D0
zs(8) = 3.1080320D0; zp(8) = 2.5240390D0; alp(8) = 4.4553710D0
gss(8) = 15.4200000D0; gsp(8) = 14.4800000D0; gpp(8) = 14.5200000D0; gp2(8) = 12.9800000D0; hsp(8) = 3.9400000D0
g1(8,1) =  0.2809620D0; g2(8,1) = 5.0000000D0; g3(8,1) = 0.8479180D0
g1(8,2) =  0.0814300D0; g2(8,2) = 7.0000000D0; g3(8,2) = 1.4450710D0

! ---- Z = 9: Fluorine (Dewar & Zoebisch, THEOCHEM 180, 1, 1988) ----
has_am1(9) = .true.; zcore(9) = 7; nqn(9) = 2; norb_ele(9) = 4
uss(9) = -136.1055790D0; upp(9) = -104.8898850D0; betas(9) = -69.5902770D0; betap(9) = -27.9223600D0
zs(9) = 3.7700820D0; zp(9) = 2.4946700D0; alp(9) = 5.5178000D0
gss(9) = 16.9200000D0; gsp(9) = 17.2500000D0; gpp(9) = 16.7100000D0; gp2(9) = 14.9100000D0; hsp(9) = 4.8300000D0
g1(9,1) =  0.2420790D0; g2(9,1) = 4.8000000D0; g3(9,1) = 0.9300000D0
g1(9,2) =  0.0036070D0; g2(9,2) = 4.6000000D0; g3(9,2) = 1.6600000D0

! ---- Z = 10: Neon ----
has_am1(10) = .true.; zcore(10) = 8; nqn(10) = 2; norb_ele(10) = 4
uss(10) = 9.6554213D0; upp(10) = -71.1385745D0; betas(10) = -0.1512354D0; betap(10) = -23.8476491D0
zs(10) = 5.9983770D0; zp(10) = 4.1699304D0; alp(10) = 2.5799642D0
gss(10) = 0.4984870D0; gsp(10) = 10.1589283D0; gpp(10) = 18.9450935D0; gp2(10) = 8.6008669D0; hsp(10) = 0.3017990D0
g1(10,1) = 0.2388679D0; g2(10,1) = 8.8109263D0; g3(10,1) = 1.1095395D0

! ---- Z = 11: Sodium ----
has_am1(11) = .true.; zcore(11) = 1; nqn(11) = 3; norb_ele(11) = 4
uss(11) = -5.0711164D0; upp(11) = -2.9704119D0; betas(11) = -1.1375097D0; betap(11) = -2.1005594D0
zs(11) = 0.7890090D0; zp(11) = 1.1399864D0; alp(11) = 6.0000025D0
gss(11) = 6.4751360D0; gsp(11) = 5.4272286D0; gpp(11) = 9.5560913D0; gp2(11) = 5.4192229D0; hsp(11) = 2.8677294D0
g1(11,1) = 0.8576729D0; g2(11,1) = 1.3171032D0; g3(11,1) = 2.0000497D0

! ---- Z = 12: Magnesium ----
has_am1(12) = .true.; zcore(12) = 2; nqn(12) = 3; norb_ele(12) = 4
uss(12) = -14.6688806D0; upp(12) = -11.8763861D0; betas(12) = -1.1883090D0; betap(12) = -5.2849791D0
zs(12) = 1.0128928D0; zp(12) = 1.1798191D0; alp(12) = 5.8667260D0
gss(12) = 6.6824002D0; gsp(12) = 7.1060848D0; gpp(12) = 9.3035830D0; gp2(12) = 9.4772262D0; hsp(12) = 0.7866442D0
g1(12,1) = 1.0000046D0; g2(12,1) = 3.0000044D0; g3(12,1) = 2.0000043D0

! ---- Z = 13: Aluminium (Dewar & Holder, Organometallics 9, 508, 1990) ----
has_am1(13) = .true.; zcore(13) = 3; nqn(13) = 3; norb_ele(13) = 4
uss(13) = -24.3535850D0; upp(13) = -18.3636450D0; betas(13) = -3.8668220D0; betap(13) = -2.3171460D0
zs(13) = 1.5165930D0; zp(13) = 1.3063470D0; alp(13) = 1.9765860D0
gss(13) = 8.0900000D0; gsp(13) = 6.6300000D0; gpp(13) = 5.9800000D0; gp2(13) = 5.4000000D0; hsp(13) = 0.7000000D0
g1(13,1) = 0.0900000D0; g2(13,1) = 12.3924430D0; g3(13,1) = 2.0503940D0

! ---- Z = 14: Silicon (Dewar & Jie, Organometallics 6, 1486, 1987) ----
has_am1(14) = .true.; zcore(14) = 4; nqn(14) = 3; norb_ele(14) = 4
uss(14) = -33.9536220D0; upp(14) = -28.9347490D0; betas(14) = -3.7848520D0; betap(14) = -1.9681230D0
zs(14) = 1.8306970D0; zp(14) = 1.2849530D0; alp(14) = 2.2578160D0
gss(14) = 9.8200000D0; gsp(14) = 8.3600000D0; gpp(14) = 7.3100000D0; gp2(14) = 6.5400000D0; hsp(14) = 1.3200000D0
g1(14,1) = 0.2500000D0; g2(14,1) = 9.0000000D0; g3(14,1) = 0.9114530D0
g1(14,2) = 0.0615130D0; g2(14,2) = 5.0000000D0; g3(14,2) = 1.9955690D0
g1(14,3) = 0.0207890D0; g2(14,3) = 5.0000000D0; g3(14,3) = 2.9906100D0

! ---- Z = 15: Phosphorus (Dewar & Jie, THEOCHEM 187, 1, 1989) ----
has_am1(15) = .true.; zcore(15) = 5; nqn(15) = 3; norb_ele(15) = 4
uss(15) = -42.0298630D0; upp(15) = -34.0307090D0; betas(15) = -6.3537640D0; betap(15) = -6.5907090D0
zs(15) = 1.9812800D0; zp(15) = 1.8751500D0; alp(15) = 2.4553220D0
gss(15) = 11.5600050D0; gsp(15) = 5.2374490D0; gpp(15) = 7.8775890D0; gp2(15) = 7.3076480D0; hsp(15) = 0.7792380D0
g1(15,1) = -0.0318270D0; g2(15,1) = 6.0000000D0; g3(15,1) = 1.4743230D0
g1(15,2) =  0.0184700D0; g2(15,2) = 7.0000000D0; g3(15,2) = 1.7793540D0
g1(15,3) =  0.0332900D0; g2(15,3) = 9.0000000D0; g3(15,3) = 3.0065760D0

! ---- Z = 16: Sulfur (Dewar & Yuan, Inorg. Chem. 29, 3881, 1990) ----
has_am1(16) = .true.; zcore(16) = 6; nqn(16) = 3; norb_ele(16) = 4
uss(16) = -56.6940560D0; upp(16) = -48.7170490D0; betas(16) = -3.9205660D0; betap(16) = -7.9052780D0
zs(16) = 2.3665150D0; zp(16) = 1.6672630D0; alp(16) = 2.4616480D0
gss(16) = 11.7863290D0; gsp(16) = 8.6631270D0; gpp(16) = 10.0393080D0; gp2(16) = 7.7816880D0; hsp(16) = 2.5321370D0
g1(16,1) = -0.5091950D0; g2(16,1) =  4.5936910D0; g3(16,1) = 0.7706650D0
g1(16,2) = -0.0118630D0; g2(16,2) =  5.8657310D0; g3(16,2) = 1.5033130D0
g1(16,3) =  0.0123340D0; g2(16,3) = 13.5573360D0; g3(16,3) = 2.0091730D0

! ---- Z = 17: Chlorine (Dewar & Zoebisch, THEOCHEM 180, 1, 1988) ----
has_am1(17) = .true.; zcore(17) = 7; nqn(17) = 3; norb_ele(17) = 4
uss(17) = -111.6139480D0; upp(17) = -76.6401070D0; betas(17) = -24.5946700D0; betap(17) = -14.6372160D0
zs(17) = 3.6313760D0; zp(17) = 2.0767990D0; alp(17) = 2.9193680D0
gss(17) = 15.0300000D0; gsp(17) = 13.1600000D0; gpp(17) = 11.3000000D0; gp2(17) = 9.9700000D0; hsp(17) = 2.4200000D0
g1(17,1) = 0.0942430D0; g2(17,1) = 4.0000000D0; g3(17,1) = 1.3000000D0
g1(17,2) = 0.0271680D0; g2(17,2) = 4.0000000D0; g3(17,2) = 2.1000000D0

! ---- Z = 18: Argon ----
has_am1(18) = .true.; zcore(18) = 8; nqn(18) = 3; norb_ele(18) = 4
uss(18) = 14.2755779D0; upp(18) = -84.6763032D0; betas(18) = -2.4380306D0; betap(18) = -22.9801169D0
zs(18) = 0.9714216D0; zp(18) = 5.9236231D0; alp(18) = 1.8714620D0
gss(18) = 0.9106879D0; gsp(18) = 16.3549177D0; gpp(18) = 19.9993788D0; gp2(18) = 12.9297003D0; hsp(18) = 0.8181126D0
g1(18,1) = 0.3969461D0; g2(18,1) = 3.8771587D0; g3(18,1) = 1.0958585D0

! ---- Z = 19: Potassium ----
has_am1(19) = .true.; zcore(19) = 1; nqn(19) = 4; norb_ele(19) = 4
uss(19) = -4.2628511D0; upp(19) = -2.6669543D0; betas(19) = -0.2601130D0; betap(19) = -1.6603661D0
zs(19) = 1.2660244D0; zp(19) = 0.9555939D0; alp(19) = 5.8806897D0
gss(19) = 10.0000250D0; gsp(19) = 4.8402183D0; gpp(19) = 2.9327889D0; gp2(19) = 2.7340015D0; hsp(19) = 3.0014514D0

! ---- Z = 20: Calcium ----
has_am1(20) = .true.; zcore(20) = 2; nqn(20) = 4; norb_ele(20) = 4
uss(20) = -12.3085333D0; upp(20) = -9.4760505D0; betas(20) = -4.2657396D0; betap(20) = -6.2934710D0
zs(20) = 1.1767754D0; zp(20) = 1.2738520D0; alp(20) = 1.2137738D0
gss(20) = 6.4320360D0; gsp(20) = 6.0410623D0; gpp(20) = 5.4337615D0; gp2(20) = 5.3548430D0; hsp(20) = 0.6525142D0

! ---- Z = 30: Zinc (Dewar & Merz, Organometallics 5, 1494, 1986) ----
has_am1(30) = .true.; zcore(30) = 2; nqn(30) = 4; norb_ele(30) = 4
uss(30) = -21.0400080D0; upp(30) = -17.6555740D0; betas(30) = -1.9974290D0; betap(30) = -4.7581190D0
zs(30) = 1.9542990D0; zp(30) = 1.3723650D0; alp(30) = 1.4845630D0
gss(30) = 11.8000000D0; gsp(30) = 11.1820180D0; gpp(30) = 13.3000000D0; gp2(30) = 12.9305200D0; hsp(30) = 0.4846060D0

! ---- Z = 31: Gallium ----
has_am1(31) = .true.; zcore(31) = 3; nqn(31) = 4; norb_ele(31) = 4
uss(31) = -29.7425311D0; upp(31) = -27.8983288D0; betas(31) = -3.9999888D0; betap(31) = -3.9993727D0
zs(31) = 4.0002160D0; zp(31) = 1.3540466D0; alp(31) = 2.0566626D0
gss(31) = 8.9143011D0; gsp(31) = 10.9447570D0; gpp(31) = 6.8859524D0; gp2(31) = 8.4778025D0; hsp(31) = 0.5996245D0
g1(31,1) = 0.0541706D0; g2(31,1) = 0.9999031D0; g3(31,1) = 2.0000642D0

! ---- Z = 32: Germanium (Dewar & Jie, Organometallics 8, 1544, 1989) ----
has_am1(32) = .true.; zcore(32) = 4; nqn(32) = 4; norb_ele(32) = 4
uss(32) = -34.1838890D0; upp(32) = -28.6408110D0; betas(32) = -4.3566070D0; betap(32) = -0.9910910D0
zs(32) = 1.2196310D0; zp(32) = 1.9827940D0; alp(32) = 2.1364050D0
gss(32) = 10.1686050D0; gsp(32) = 8.1444730D0; gpp(32) = 6.6719020D0; gp2(32) = 6.2697060D0; hsp(32) = 0.9370930D0

! ---- Z = 33: Arsenic ----
has_am1(33) = .true.; zcore(33) = 5; nqn(33) = 4; norb_ele(33) = 4
uss(33) = -41.6817510D0; upp(33) = -33.4506152D0; betas(33) = -5.6481504D0; betap(33) = -4.9979109D0
zs(33) = 2.2576897D0; zp(33) = 1.7249710D0; alp(33) = 2.2405380D0
gss(33) = 11.0962258D0; gsp(33) = 4.9259328D0; gpp(33) = 7.8781648D0; gp2(33) = 7.5961088D0; hsp(33) = 0.6246173D0
g1(33,1) = -0.0073614D0; g2(33,1) = 4.9433993D0; g3(33,1) = 1.4544264D0
g1(33,2) =  0.0437629D0; g2(33,2) = 3.1944613D0; g3(33,2) = 2.0144939D0

! ---- Z = 34: Selenium ----
has_am1(34) = .true.; zcore(34) = 6; nqn(34) = 4; norb_ele(34) = 4
uss(34) = -41.9984056D0; upp(34) = -32.8575485D0; betas(34) = -3.1470826D0; betap(34) = -6.1468406D0
zs(34) = 2.6841570D0; zp(34) = 2.0506164D0; alp(34) = 2.6375694D0
gss(34) = 6.7908891D0; gsp(34) = 6.4812786D0; gpp(34) = 6.4769273D0; gp2(34) = 5.2796993D0; hsp(34) = 4.4548356D0
g1(34,1) = 0.1116681D0; g2(34,1) = 6.5086644D0; g3(34,1) = 1.4981077D0
g1(34,2) = 0.0396143D0; g2(34,2) = 6.5241228D0; g3(34,2) = 2.0751916D0

! ---- Z = 35: Bromine (Dewar & Zoebisch, THEOCHEM 180, 1, 1988) ----
has_am1(35) = .true.; zcore(35) = 7; nqn(35) = 4; norb_ele(35) = 4
uss(35) = -104.6560630D0; upp(35) = -74.9300520D0; betas(35) = -19.3998800D0; betap(35) = -8.9571950D0
zs(35) = 3.0641330D0; zp(35) = 2.0383330D0; alp(35) = 2.5765460D0
gss(35) = 15.0364395D0; gsp(35) = 13.0346824D0; gpp(35) = 11.2763254D0; gp2(35) = 9.8544255D0; hsp(35) = 2.4558683D0
g1(35,1) = 0.0666850D0; g2(35,1) = 4.0000000D0; g3(35,1) = 1.5000000D0
g1(35,2) = 0.0255680D0; g2(35,2) = 4.0000000D0; g3(35,2) = 2.3000000D0

! ---- Z = 36: Krypton ----
has_am1(36) = .true.; zcore(36) = 8; nqn(36) = 4; norb_ele(36) = 4
uss(36) = 9.7991938D0; upp(36) = -73.8601784D0; betas(36) = -1.2088255D0; betap(36) = -8.1956064D0
zs(36) = 3.5931632D0; zp(36) = 2.0944633D0; alp(36) = 1.7973083D0
gss(36) = 0.7171517D0; gsp(36) = 9.5290790D0; gpp(36) = 19.9666844D0; gp2(36) = 11.2405905D0; hsp(36) = 2.1732260D0
g1(36,1) = 0.8882237D0; g2(36,1) = 8.7917499D0; g3(36,1) = 1.6319435D0

! ---- Z = 37: Rubidium ----
has_am1(37) = .true.; zcore(37) = 1; nqn(37) = 5; norb_ele(37) = 4
uss(37) = -4.4990147D0; upp(37) = -2.9263643D0; betas(37) = -1.9999892D0; betap(37) = -4.4131246D0
zs(37) = 4.0000187D0; zp(37) = 1.0140619D0; alp(37) = 1.1550020D0
gss(37) = 18.7604025D0; gsp(37) = 18.0931959D0; gpp(37) = 10.8002500D0; gp2(37) = 9.5613216D0; hsp(37) = 0.7084525D0
g1(37,1) = 0.6444472D0; g2(37,1) = 0.9994819D0; g3(37,1) = 2.0004780D0

! ---- Z = 38: Strontium ----
has_am1(38) = .true.; zcore(38) = 2; nqn(38) = 5; norb_ele(38) = 4
uss(38) = -10.9278146D0; upp(38) = -8.5185910D0; betas(38) = -9.6008645D0; betap(38) = -3.0661804D0
zs(38) = 1.5236848D0; zp(38) = 1.5723524D0; alp(38) = 4.6716058D0
gss(38) = 5.1033321D0; gsp(38) = 4.4927652D0; gpp(38) = 4.2101543D0; gp2(38) = 4.3004995D0; hsp(38) = 0.7724969D0

! ---- Z = 49: Indium ----
has_am1(49) = .true.; zcore(49) = 3; nqn(49) = 5; norb_ele(49) = 4
uss(49) = -28.2223064D0; upp(49) = -18.3287837D0; betas(49) = -6.1333658D0; betap(49) = -0.9999602D0
zs(49) = 1.8281576D0; zp(49) = 1.4847500D0; alp(49) = 1.8590637D0
gss(49) = 9.3685202D0; gsp(49) = 6.6873024D0; gpp(49) = 5.9406805D0; gp2(49) = 4.9356943D0; hsp(49) = 0.5998997D0
g1(49,1) = 0.1182997D0; g2(49,1) = 1.0033833D0; g3(49,1) = 1.8646418D0

! ---- Z = 50: Tin ----
has_am1(50) = .true.; zcore(50) = 4; nqn(50) = 5; norb_ele(50) = 4
uss(50) = -26.6529104D0; upp(50) = -12.7840857D0; betas(50) = -1.9999126D0; betap(50) = -2.1702085D0
zs(50) = 1.6182807D0; zp(50) = 1.5084984D0; alp(50) = 1.6753624D0
gss(50) = 7.0918140D0; gsp(50) = 2.9999326D0; gpp(50) = 5.3314764D0; gp2(50) = 3.5204737D0; hsp(50) = 2.9523812D0
g1(50,1) = -0.3446636D0; g2(50,1) = 1.9822018D0; g3(50,1) = 1.3433163D0

! ---- Z = 51: Antimony ----
has_am1(51) = .true.; zcore(51) = 5; nqn(51) = 5; norb_ele(51) = 4
uss(51) = -44.4381620D0; upp(51) = -32.3895140D0; betas(51) = -7.3823300D0; betap(51) = -3.6331190D0
zs(51) = 2.2548230D0; zp(51) = 2.2185920D0; alp(51) = 2.2763310D0
gss(51) = 11.4302510D0; gsp(51) = 5.7879220D0; gpp(51) = 6.4240940D0; gp2(51) = 6.8491810D0; hsp(51) = 0.5883400D0
g1(51,1) = -0.5964470D0; g2(51,1) = 6.0279500D0; g3(51,1) = 1.7103670D0
g1(51,2) =  0.8955130D0; g2(51,2) = 3.0281090D0; g3(51,2) = 1.5383180D0

! ---- Z = 52: Tellurium ----
has_am1(52) = .true.; zcore(52) = 6; nqn(52) = 5; norb_ele(52) = 4
uss(52) = -39.2454230D0; upp(52) = -30.8515845D0; betas(52) = -8.3897294D0; betap(52) = -5.1065429D0
zs(52) = 2.1321165D0; zp(52) = 1.9712680D0; alp(52) = 6.0171167D0
gss(52) = 4.9925231D0; gsp(52) = 4.9721484D0; gpp(52) = 7.2097852D0; gp2(52) = 5.6211521D0; hsp(52) = 4.0071821D0
g1(52,1) = 0.4873378D0; g2(52,1) = 6.0519413D0; g3(52,1) = 1.3079857D0
g1(52,2) = 0.1520464D0; g2(52,2) = 3.8304067D0; g3(52,2) = 2.0899707D0

! ---- Z = 53: Iodine (Dewar & Zoebisch, THEOCHEM 180, 1, 1988) ----
has_am1(53) = .true.; zcore(53) = 7; nqn(53) = 5; norb_ele(53) = 4
uss(53) = -103.5896630D0; upp(53) = -74.4299970D0; betas(53) = -8.4433270D0; betap(53) = -6.3234050D0
zs(53) = 2.1028580D0; zp(53) = 2.1611530D0; alp(53) = 2.2994240D0
gss(53) = 15.0404486D0; gsp(53) = 13.0565580D0; gpp(53) = 11.1477837D0; gp2(53) = 9.9140907D0; hsp(53) = 2.4563820D0
g1(53,1) = 0.0043610D0; g2(53,1) = 2.3000000D0; g3(53,1) = 1.8000000D0
g1(53,2) = 0.0157060D0; g2(53,2) = 3.0000000D0; g3(53,2) = 2.2400000D0

! ---- Z = 54: Xenon ----
has_am1(54) = .true.; zcore(54) = 8; nqn(54) = 5; norb_ele(54) = 4
uss(54) = 29.9974173D0; upp(54) = -109.1315491D0; betas(54) = -3.6467952D0; betap(54) = -4.9334990D0
zs(54) = 4.9675243D0; zp(54) = 3.1432142D0; alp(54) = 3.8260675D0
gss(54) = 5.3202333D0; gsp(54) = 8.8602024D0; gpp(54) = 12.4851787D0; gp2(54) = 19.1130026D0; hsp(54) = 2.4600467D0
g1(54,1) = 1.0074929D0; g2(54,1) = 2.7775892D0; g3(54,1) = 0.5351145D0

! ---- Z = 55: Cesium ----
has_am1(55) = .true.; zcore(55) = 1; nqn(55) = 6; norb_ele(55) = 4
uss(55) = -3.1358230D0; upp(55) = -1.6791847D0; betas(55) = -4.4412054D0; betap(55) = -4.3246899D0
zs(55) = 5.7873708D0; zp(55) = 1.0311693D0; alp(55) = 0.5267821D0
gss(55) = 3.8928349D0; gsp(55) = 2.9638098D0; gpp(55) = 5.6069289D0; gp2(55) = 3.5192887D0; hsp(55) = 0.3994827D0
g1(55,1) = -1.0009018D0; g2(55,1) = 2.4474604D0; g3(55,1) = 0.6728225D0

! ---- Z = 56: Barium ----
has_am1(56) = .true.; zcore(56) = 2; nqn(56) = 6; norb_ele(56) = 4
uss(56) = -10.1164434D0; upp(56) = -8.0393806D0; betas(56) = -9.9997673D0; betap(56) = -9.7724365D0
zs(56) = 1.9136517D0; zp(56) = 1.3948894D0; alp(56) = 0.9963852D0
gss(56) = 4.8572599D0; gsp(56) = 4.4042932D0; gpp(56) = 4.7218273D0; gp2(56) = 4.8406105D0; hsp(56) = 0.5159824D0

! ---- Z = 80: Mercury (Dewar & Jie, Organometallics 8, 1547, 1989) ----
has_am1(80) = .true.; zcore(80) = 2; nqn(80) = 6; norb_ele(80) = 4
uss(80) = -19.9415780D0; upp(80) = -11.1108700D0; betas(80) = -0.9086570D0; betap(80) = -4.9093840D0
zs(80) = 2.0364130D0; zp(80) = 1.9557660D0; alp(80) = 1.4847340D0
gss(80) = 10.8000000D0; gsp(80) = 9.3000000D0; gpp(80) = 14.3000000D0; gp2(80) = 13.5000000D0; hsp(80) = 1.3000000D0

! ---- Z = 81: Thallium ----
has_am1(81) = .true.; zcore(81) = 3; nqn(81) = 6; norb_ele(81) = 4
uss(81) = -29.8282621D0; upp(81) = -30.5358091D0; betas(81) = -6.6096803D0; betap(81) = -6.5157709D0
zs(81) = 3.8077333D0; zp(81) = 1.5511578D0; alp(81) = 1.2571916D0
gss(81) = 9.0641669D0; gsp(81) = 12.5941972D0; gpp(81) = 10.2189635D0; gp2(81) = 13.0987769D0; hsp(81) = 0.5997632D0
g1(81,1) = -0.5293156D0; g2(81,1) = 1.2083491D0; g3(81,1) = 1.4794195D0

! ---- Z = 82: Lead ----
has_am1(82) = .true.; zcore(82) = 4; nqn(82) = 6; norb_ele(82) = 4
uss(82) = -38.6798569D0; upp(82) = -26.4559953D0; betas(82) = -6.5924919D0; betap(82) = -1.3368867D0
zs(82) = 2.4432161D0; zp(82) = 1.5506706D0; alp(82) = 1.6534073D0
gss(82) = 8.6199280D0; gsp(82) = 7.6465534D0; gpp(82) = 6.7366709D0; gp2(82) = 5.4967156D0; hsp(82) = 1.2176598D0
g1(82,1) = -0.3085992D0; g2(82,1) = 3.0001372D0; g3(82,1) = 1.6877190D0

! ---- Z = 83: Bismuth ----
has_am1(83) = .true.; zcore(83) = 5; nqn(83) = 6; norb_ele(83) = 4
uss(83) = -42.0556490D0; upp(83) = -34.9221058D0; betas(83) = -0.9993474D0; betap(83) = -1.8948197D0
zs(83) = 4.0007862D0; zp(83) = 0.9547714D0; alp(83) = 1.9060635D0
gss(83) = 10.3839608D0; gsp(83) = 5.7403240D0; gpp(83) = 12.2196363D0; gp2(83) = 11.2050063D0; hsp(83) = 5.0004083D0
g1(83,1) = -1.0004931D0; g2(83,1) = 1.5860780D0; g3(83,1) = 1.1085026D0

! Compute derived Dewar-Thiel multipole separations (dd, qq) and additive
! reciprocals (am, ad, aq) in atomic units for all active elements.
do i = 1, 107
    if (.not. has_am1(i)) cycle
    am(i) = gss(i) / ev_au
    if (norb_ele(i) == 1) then
        ad(i) = am(i)
        aq(i) = am(i)
        dd(i) = 0.0D0
        qq(i) = 0.0D0
        cycle
    end if

    qn = dble(nqn(i))
    zp(i) = max(0.3D0, zp(i))
    dd(i) = (2.0D0 * qn + 1.0D0) * (4.0D0 * zs(i) * zp(i))**(qn + 0.5D0) / &
            ((zs(i) + zp(i))**(2.0D0 * qn + 2.0D0) * sqrt(3.0D0))
    qq(i) = sqrt((4.0D0 * qn * qn + 6.0D0 * qn + 2.0D0) / 20.0D0) / zp(i)

    hsp_eff = max(1.0D-7, hsp(i))
    hpp_eff = max(0.1D0, 0.5D0 * (gpp(i) - gp2(i)))

    ! Solve 0.5*ad - 0.5/sqrt(4*dd^2 + 1/ad^2) = hsp_eff / ev_au via secant method
    d1 = (hsp_eff / (ev_au * dd(i) * dd(i)))**(1.0D0 / 3.0D0)
    d2 = d1 + 0.04D0
    do j = 1, 30
        df = d2 - d1
        f1 = 0.5D0 * d1 - 0.5D0 / sqrt(4.0D0 * dd(i)*dd(i) + 1.0D0 / (d1*d1))
        f2 = 0.5D0 * d2 - 0.5D0 / sqrt(4.0D0 * dd(i)*dd(i) + 1.0D0 / (d2*d2))
        if (abs(f2 - f1) < 1.0D-25) exit
        d3 = d1 + df * (hsp_eff / ev_au - f1) / (f2 - f1)
        d1 = d2
        d2 = max(1.0D-8, d3)
        if (abs(d2 - d1) < 1.0D-14) exit
    end do
    ad(i) = d2

    ! Solve 0.25*aq - 0.5/sqrt(4*qq^2 + 1/aq^2) + 0.25/sqrt(8*qq^2 + 1/aq^2) = hpp_eff / ev_au
    q1 = (16.0D0 * hpp_eff / (ev_au * 48.0D0 * qq(i)**4))**0.2D0
    q2 = q1 + 0.04D0
    do j = 1, 30
        qf = q2 - q1
        g1_v = 0.25D0 * q1 - 0.5D0 / sqrt(4.0D0 * qq(i)*qq(i) + 1.0D0 / (q1*q1)) + &
               0.25D0 / sqrt(8.0D0 * qq(i)*qq(i) + 1.0D0 / (q1*q1))
        g2_v = 0.25D0 * q2 - 0.5D0 / sqrt(4.0D0 * qq(i)*qq(i) + 1.0D0 / (q2*q2)) + &
               0.25D0 / sqrt(8.0D0 * qq(i)*qq(i) + 1.0D0 / (q2*q2))
        if (abs(g2_v - g1_v) < 1.0D-25) exit
        q3 = q1 + qf * (hpp_eff / ev_au - g1_v) / (g2_v - g1_v)
        q1 = q2
        q2 = max(1.0D-8, q3)
        if (abs(q2 - q1) < 1.0D-14) exit
    end do
    aq(i) = q2
end do
end subroutine


!!---- Construct a right-handed orthonormal local frame U4 = diag(1, R)
!!     for atom pair A -> B where local +z points along vec = r_B - r_A.
!!     Columns of R are (e_x, e_y, e_z) in Cartesian coordinates.
subroutine am1_build_local_frame(vec, U4)
implicit none
real*8,intent(in) :: vec(3)
real*8,intent(out) :: U4(4, 4)
real*8 :: r, ez(3), ex(3), ey(3), ref(3), nrm

r = sqrt(vec(1)*vec(1) + vec(2)*vec(2) + vec(3)*vec(3))
ez(:) = vec(:) / r

! Pick a reference vector least aligned with ez to avoid numerical singularity
if (abs(ez(1)) <= abs(ez(2)) .and. abs(ez(1)) <= abs(ez(3))) then
    ref = (/ 1.0D0, 0.0D0, 0.0D0 /)
else if (abs(ez(2)) <= abs(ez(3))) then
    ref = (/ 0.0D0, 1.0D0, 0.0D0 /)
else
    ref = (/ 0.0D0, 0.0D0, 1.0D0 /)
end if

! ex = normalize(ref - (ref . ez) * ez)
ex(:) = ref(:) - (ref(1)*ez(1) + ref(2)*ez(2) + ref(3)*ez(3)) * ez(:)
nrm = sqrt(ex(1)*ex(1) + ex(2)*ex(2) + ex(3)*ex(3))
ex(:) = ex(:) / nrm

! ey = ez x ex (right-handed triad: ex x ey = ez)
ey(1) = ez(2) * ex(3) - ez(3) * ex(2)
ey(2) = ez(3) * ex(1) - ez(1) * ex(3)
ey(3) = ez(1) * ex(2) - ez(2) * ex(1)

U4 = 0.0D0
U4(1, 1) = 1.0D0
U4(2:4, 2) = ex(:)
U4(2:4, 3) = ey(:)
U4(2:4, 4) = ez(:)
end subroutine


!!---- Compute exact analytical diatomic Slater-type orbital overlap integral
!!     S(na, la, m; nb, lb, m) with positive lobe convention (both local z-axes
!!     pointing toward each other, as in Mulliken/Roothaan/MOPAC ss formula).
!!     Supports principal quantum numbers na, nb = 1..6 and la, lb = 0..1, m = 0..1.
subroutine am1_sto_overlap_local(na, nb, la, lb, m, za, zb, r_bohr, sval)
implicit none
integer,intent(in) :: na, nb, la, lb, m
real*8,intent(in) :: za, zb, r_bohr
real*8,intent(out) :: sval

integer,parameter :: maxk = 16
integer :: i, j, k1, k2, k3, k4, k5, k6, ia, ib, ic, id, iab, iaf, ibf, n, last_m
real*8 :: p, b, quo, exp_p, absb, exp_b, exp_mb, fact(0:24), bi(0:16, 0:16)
real*8 :: af(0:20), bf(0:20), aff_a, aff_b, sum_tot, sum1, y, term, sgn

if (r_bohr > 40.0D0) then
    sval = 0.0D0
    return
end if

! Factorials 0!..24!
fact(0) = 1.0D0
do i = 1, 24
    fact(i) = fact(i - 1) * dble(i)
end do

! Binomial coefficients C(i, j)
bi = 0.0D0
do i = 0, 16
    bi(i, 0) = 1.0D0
    bi(i, i) = 1.0D0
    do j = 1, i - 1
        bi(i, j) = bi(i - 1, j - 1) + bi(i - 1, j)
    end do
end do

! Auxiliary A_n(p) = integral_1^inf t^n exp(-p t) dt
p = 0.5D0 * (za + zb) * r_bohr
b = 0.5D0 * (za - zb) * r_bohr
if (p > 75.0D0 .or. (p - abs(b)) > 55.0D0) then
    sval = 0.0D0
    return
end if
quo = 1.0D0 / p
exp_p = exp(-p)
af(0) = quo * exp_p
do n = 1, maxk
    af(n) = dble(n) * quo * af(n - 1) + af(0)
end do

! Auxiliary B_n(b) = integral_{-1}^{1} t^n exp(-b t) dt
absb = abs(b)
if (absb <= 1.0D-8) then
    do i = 0, maxk
        if (mod(i, 2) == 0) then
            bf(i) = 2.0D0 / dble(i + 1)
        else
            bf(i) = 0.0D0
        end if
    end do
else if (absb <= 3.0D0) then
    ! Convergent Maclaurin series (avoids catastrophic cancellation for small |b|)
    last_m = 22
    do i = 0, maxk
        y = 0.0D0
        do j = 0, last_m
            if (mod(j + i, 2) == 0) then
                term = ((-b)**j) * 2.0D0 / (fact(j) * dble(j + i + 1))
                y = y + term
            end if
        end do
        bf(i) = y
    end do
else
    exp_b = exp(b)
    exp_mb = 1.0D0 / exp_b
    bf(0) = (exp_b - exp_mb) / b
    do i = 1, maxk
        if (mod(i, 2) == 0) then
            sgn = 1.0D0
        else
            sgn = -1.0D0
        end if
        bf(i) = (dble(i) * bf(i - 1) + sgn * exp_b - exp_mb) / b
    end do
end if

! Angular coefficients for s (l=0) and p (l=1)
if (la == 1 .and. m == 1) then
    aff_a = sqrt(0.5D0)
else
    aff_a = 1.0D0
end if
if (lb == 1 .and. m == 1) then
    aff_b = sqrt(0.5D0)
else
    aff_b = 1.0D0
end if

ia = na - la
ic = la - m
ib = nb - lb
id = lb - m
iab = ia + ib

sum1 = 0.0D0
do k1 = 0, ia
    do k2 = 0, ib
        do k3 = 0, ic
            do k4 = 0, id
                do k5 = 0, m
                    iaf = iab - k1 - k2 + k3 + k4 + 2 * k5
                    do k6 = 0, m
                        ibf = k1 + k2 + k3 + k4 + 2 * k6
                        if (mod(m + k2 + k4 + k5 + k6, 2) == 0) then
                            sgn = 1.0D0
                        else
                            sgn = -1.0D0
                        end if
                        sum1 = sum1 + bi(id, k4) * bi(ic, k3) * bi(ib, k2) * bi(ia, k1) * &
                                      bi(m, k5) * bi(m, k6) * sgn * af(iaf) * bf(ibf)
                    end do
                end do
            end do
        end do
    end do
end do

sum_tot = sum1 * aff_a * aff_b
sval = sum_tot * (r_bohr**(na + nb + 1)) * (za**na) * (zb**nb) * 0.5D0 * &
       sqrt(za * zb * dble((2*la + 1) * (2*lb + 1)) / (fact(2*na) * fact(2*nb)))
end subroutine


!!---- Compute the 4x4 Cartesian Slater overlap matrix block S_AB between atom A
!!     and atom B using the shared right-handed local frame U4 (local +z along A->B).
subroutine am1_pair_overlap(ni, nj, nqn, norb_ele, zs, zp, r_bohr, U4, sblk)
implicit none
integer,intent(in) :: ni, nj, nqn(107), norb_ele(107)
real*8,intent(in) :: zs(107), zp(107), r_bohr, U4(4, 4)
real*8,intent(out) :: sblk(4, 4)

real*8 :: sloc(4, 4), s_ss, s_ps, s_sp, s_sig, s_pi, tmp(4, 4)
integer :: na, nb, la_n, lb_n

sloc = 0.0D0
sblk = 0.0D0
na = nqn(ni)
nb = nqn(nj)
la_n = norb_ele(ni)
lb_n = norb_ele(nj)

! (s_A | s_B)
call am1_sto_overlap_local(na, nb, 0, 0, 0, zs(ni), zs(nj), r_bohr, s_ss)
sloc(1, 1) = s_ss

! (p_zA | s_B): positive lobe of p_zA points toward B (+z) => positive sign
if (la_n == 4) then
    call am1_sto_overlap_local(na, nb, 1, 0, 0, zp(ni), zs(nj), r_bohr, s_ps)
    sloc(4, 1) = s_ps
end if

! (s_A | p_zB): positive lobe of p_zB points away from A (+z) => negative sign
if (lb_n == 4) then
    call am1_sto_overlap_local(na, nb, 0, 1, 0, zs(ni), zp(nj), r_bohr, s_sp)
    sloc(1, 4) = -s_sp
end if

! (p_A | p_B): p_zA(+z) vs p_zB(+z) is head-to-tail (negative); p_x/p_y parallel (positive)
if (la_n == 4 .and. lb_n == 4) then
    call am1_sto_overlap_local(na, nb, 1, 1, 0, zp(ni), zp(nj), r_bohr, s_sig)
    call am1_sto_overlap_local(na, nb, 1, 1, 1, zp(ni), zp(nj), r_bohr, s_pi)
    sloc(2, 2) =  s_pi
    sloc(3, 3) =  s_pi
    sloc(4, 4) = -s_sig
end if

! Rotate back to global Cartesian AO basis: S_cart = U4 * S_loc * U4^T
tmp = matmul(U4, sloc)
sblk = matmul(tmp, transpose(U4))
end subroutine


!!---- Compute the Dewar-Thiel two-center two-electron repulsion integrals (eV)
!!     in the shared right-handed local frame (atom A at z=0, atom B at z=+R).
!!     Symmetric pair indices 1..10 follow (a >= b) with orbital order (1=s,2=px,3=py,4=pz):
!!       1:(s,s)   2:(px,s)  3:(px,px) 4:(py,s)  5:(py,px)
!!       6:(py,py) 7:(pz,s)  8:(pz,px) 9:(pz,py) 10:(pz,pz)
subroutine am1_pair_2e_local(ni, nj, r_bohr, norb_ele, dd, qq, am, ad, aq, ev_au, g_loc)
implicit none
integer,intent(in) :: ni, nj, norb_ele(107)
real*8,intent(in) :: r_bohr, dd(107), qq(107), am(107), ad(107), aq(107), ev_au
real*8,intent(out) :: g_loc(10, 10)

real*8 :: r, r2, ev1, ev2, ev3, ev4
real*8 :: aee, ade, aqe, aed, aeq, axx, adq, aqd, aqq
real*8 :: da, db, qa, qb, qa2, qb2
real*8 :: ee, dze, qzze, qxxe, edz, eqzz, eqxx
real*8 :: dxdx, dzdz, dzqxx, qxxdz, dzqzz, qzzdz
real*8 :: qxxqxx, qxxqyy, qxxqzz, qzzqxx, qzzqzz
real*8 :: dxqxz, qxzdx, qxzqxz, pxy_pxy
logical :: si, sj

g_loc = 0.0D0
r = r_bohr
r2 = r * r
ev1 = 0.5D0 * ev_au
ev2 = 0.25D0 * ev_au
ev3 = 0.125D0 * ev_au
ev4 = 0.0625D0 * ev_au

si = (norb_ele(ni) == 4)
sj = (norb_ele(nj) == 4)

aee = (0.5D0 / am(ni) + 0.5D0 / am(nj))**2
ee = ev_au / sqrt(r2 + aee)
g_loc(1, 1) = ee

if (.not. si .and. .not. sj) return

! Atom A multipole interaction with Atom B monopole (s_B s_B)
if (si) then
    da = dd(ni)
    qa = qq(ni)
    qa2 = 2.0D0 * qa
    ade = (0.5D0 / ad(ni) + 0.5D0 / am(nj))**2
    aqe = (0.5D0 / aq(ni) + 0.5D0 / am(nj))**2

    ! (pz_A s_A | s_B s_B): +1/2 at +da (dist r-da), -1/2 at -da (dist r+da)
    dze = ev1 / sqrt((r - da)**2 + ade) - ev1 / sqrt((r + da)**2 + ade)
    qzze = ev2 / sqrt((r - qa2)**2 + aqe) + ev2 / sqrt((r + qa2)**2 + aqe) - ev1 / sqrt(r2 + aqe)
    qxxe = ev1 / sqrt(r2 + qa2*qa2 + aqe) - ev1 / sqrt(r2 + aqe)

    g_loc(7, 1)  = dze
    g_loc(10, 1) = ee + qzze
    g_loc(3, 1)  = ee + qxxe
    g_loc(6, 1)  = ee + qxxe
end if

! Atom A monopole (s_A s_A) interaction with Atom B multipole
if (sj) then
    db = dd(nj)
    qb = qq(nj)
    qb2 = 2.0D0 * qb
    aed = (0.5D0 / am(ni) + 0.5D0 / ad(nj))**2
    aeq = (0.5D0 / am(ni) + 0.5D0 / aq(nj))**2

    ! (s_A s_A | pz_B s_B): +1/2 at r+db, -1/2 at r-db
    edz = ev1 / sqrt((r + db)**2 + aed) - ev1 / sqrt((r - db)**2 + aed)
    eqzz = ev2 / sqrt((r - qb2)**2 + aeq) + ev2 / sqrt((r + qb2)**2 + aeq) - ev1 / sqrt(r2 + aeq)
    eqxx = ev1 / sqrt(r2 + qb2*qb2 + aeq) - ev1 / sqrt(r2 + aeq)

    g_loc(1, 7)  = edz
    g_loc(1, 10) = ee + eqzz
    g_loc(1, 3)  = ee + eqxx
    g_loc(1, 6)  = ee + eqxx
end if

if (.not. (si .and. sj)) return

! Heavy-Heavy multipole-multipole terms
axx = (0.5D0 / ad(ni) + 0.5D0 / ad(nj))**2
adq = (0.5D0 / ad(ni) + 0.5D0 / aq(nj))**2
aqd = (0.5D0 / aq(ni) + 0.5D0 / ad(nj))**2
aqq = (0.5D0 / aq(ni) + 0.5D0 / aq(nj))**2

! Dipole-Dipole
dxdx = ev1 / sqrt(r2 + (da - db)**2 + axx) - ev1 / sqrt(r2 + (da + db)**2 + axx)
dzdz = ev2 / sqrt((r - da + db)**2 + axx) + ev2 / sqrt((r + da - db)**2 + axx) &
     - ev2 / sqrt((r - da - db)**2 + axx) - ev2 / sqrt((r + da + db)**2 + axx)

! Dipole(A) - Quadrupole(B)
dzqxx = ev2 / sqrt((r - da)**2 + qb2*qb2 + adq) - ev2 / sqrt((r + da)**2 + qb2*qb2 + adq) &
      - ev2 / sqrt((r - da)**2 + adq)           + ev2 / sqrt((r + da)**2 + adq)
dzqzz = ev3 / sqrt((r - da + qb2)**2 + adq) + ev3 / sqrt((r - da - qb2)**2 + adq) &
      - ev3 / sqrt((r + da + qb2)**2 + adq) - ev3 / sqrt((r + da - qb2)**2 + adq) &
      - ev2 / sqrt((r - da)**2 + adq)       + ev2 / sqrt((r + da)**2 + adq)

! Quadrupole(A) - Dipole(B)
qxxdz = ev2 / sqrt((r + db)**2 + qa2*qa2 + aqd) - ev2 / sqrt((r - db)**2 + qa2*qa2 + aqd) &
      - ev2 / sqrt((r + db)**2 + aqd)           + ev2 / sqrt((r - db)**2 + aqd)
qzzdz = ev3 / sqrt((r - qa2 + db)**2 + aqd) - ev3 / sqrt((r - qa2 - db)**2 + aqd) &
      + ev3 / sqrt((r + qa2 + db)**2 + aqd) - ev3 / sqrt((r + qa2 - db)**2 + aqd) &
      - ev2 / sqrt((r + db)**2 + aqd)       + ev2 / sqrt((r - db)**2 + aqd)

! Dipole(pi) - Quadrupole(pi-sigma)
dxqxz = -ev2 / sqrt((r - qb)**2 + (da - qb)**2 + adq) + ev2 / sqrt((r - qb)**2 + (da + qb)**2 + adq) &
        +ev2 / sqrt((r + qb)**2 + (da - qb)**2 + adq) - ev2 / sqrt((r + qb)**2 + (da + qb)**2 + adq)
qxzdx =  ev2 / sqrt((r - qa)**2 + (qa - db)**2 + aqd) - ev2 / sqrt((r - qa)**2 + (qa + db)**2 + aqd) &
        -ev2 / sqrt((r + qa)**2 + (qa - db)**2 + aqd) + ev2 / sqrt((r + qa)**2 + (qa + db)**2 + aqd)

! Quadrupole - Quadrupole
qxxqxx = ev3 / sqrt(r2 + (qa2 - qb2)**2 + aqq) + ev3 / sqrt(r2 + (qa2 + qb2)**2 + aqq) &
       - ev2 / sqrt(r2 + qa2*qa2 + aqq)        - ev2 / sqrt(r2 + qb2*qb2 + aqq) &
       + ev2 / sqrt(r2 + aqq)
qxxqyy = ev2 / sqrt(r2 + qa2*qa2 + qb2*qb2 + aqq) &
       - ev2 / sqrt(r2 + qa2*qa2 + aqq) - ev2 / sqrt(r2 + qb2*qb2 + aqq) &
       + ev2 / sqrt(r2 + aqq)
qxxqzz = ev3 / sqrt((r - qb2)**2 + qa2*qa2 + aqq) + ev3 / sqrt((r + qb2)**2 + qa2*qa2 + aqq) &
       - ev3 / sqrt((r - qb2)**2 + aqq)           - ev3 / sqrt((r + qb2)**2 + aqq) &
       - ev2 / sqrt(r2 + qa2*qa2 + aqq)           + ev2 / sqrt(r2 + aqq)
qzzqxx = ev3 / sqrt((r - qa2)**2 + qb2*qb2 + aqq) + ev3 / sqrt((r + qa2)**2 + qb2*qb2 + aqq) &
       - ev3 / sqrt((r - qa2)**2 + aqq)           - ev3 / sqrt((r + qa2)**2 + aqq) &
       - ev2 / sqrt(r2 + qb2*qb2 + aqq)           + ev2 / sqrt(r2 + aqq)
qzzqzz = ev4 / sqrt((r + qa2 - qb2)**2 + aqq) + ev4 / sqrt((r + qa2 + qb2)**2 + aqq) &
       + ev4 / sqrt((r - qa2 - qb2)**2 + aqq) + ev4 / sqrt((r - qa2 + qb2)**2 + aqq) &
       - ev3 / sqrt((r - qa2)**2 + aqq)       - ev3 / sqrt((r + qa2)**2 + aqq) &
       - ev3 / sqrt((r - qb2)**2 + aqq)       - ev3 / sqrt((r + qb2)**2 + aqq) &
       + ev2 / sqrt(r2 + aqq)
qxzqxz =  ev3 / sqrt((r + qa - qb)**2 + (qa - qb)**2 + aqq) - ev3 / sqrt((r + qa - qb)**2 + (qa + qb)**2 + aqq) &
        - ev3 / sqrt((r + qa + qb)**2 + (qa - qb)**2 + aqq) + ev3 / sqrt((r + qa + qb)**2 + (qa + qb)**2 + aqq) &
        - ev3 / sqrt((r - qa - qb)**2 + (qa - qb)**2 + aqq) + ev3 / sqrt((r - qa - qb)**2 + (qa + qb)**2 + aqq) &
        + ev3 / sqrt((r - qa + qb)**2 + (qa - qb)**2 + aqq) - ev3 / sqrt((r - qa + qb)**2 + (qa + qb)**2 + aqq)
pxy_pxy = 0.5D0 * (qxxqxx - qxxqyy)

! Populate all nonzero local-frame elements of g_loc(1..10, 1..10)
! Pair indices: 1=ss, 2=pxs, 3=pxpx, 4=pys, 5=pypx, 6=pypy, 7=pzs, 8=pzpx, 9=pzpy, 10=pzpz
g_loc(7, 7)   = dzdz
g_loc(2, 2)   = dxdx
g_loc(4, 4)   = dxdx

g_loc(10, 7)  = edz + qzzdz
g_loc(3, 7)   = edz + qxxdz
g_loc(6, 7)   = edz + qxxdz

g_loc(7, 10)  = dze + dzqzz
g_loc(7, 3)   = dze + dzqxx
g_loc(7, 6)   = dze + dzqxx

g_loc(8, 2)   = qxzdx
g_loc(9, 4)   = qxzdx
g_loc(2, 8)   = dxqxz
g_loc(4, 9)   = dxqxz

g_loc(10, 10) = ee + eqzz + qzze + qzzqzz
g_loc(3, 10)  = ee + eqzz + qxxe + qxxqzz
g_loc(6, 10)  = ee + eqzz + qxxe + qxxqzz
g_loc(10, 3)  = ee + eqxx + qzze + qzzqxx
g_loc(10, 6)  = ee + eqxx + qzze + qzzqxx

g_loc(3, 3)   = ee + eqxx + qxxe + qxxqxx
g_loc(6, 6)   = ee + eqxx + qxxe + qxxqxx
g_loc(3, 6)   = ee + eqxx + qxxe + qxxqyy
g_loc(6, 3)   = ee + eqxx + qxxe + qxxqyy

g_loc(8, 8)   = qxzqxz
g_loc(9, 9)   = qxzqxz
g_loc(5, 5)   = pxy_pxy
end subroutine


!!---- Rotate local-frame 2-center 2-electron integral matrix g_loc(1..10,1..10)
!!     into the global Cartesian AO frame using U4 = diag(1, R).
subroutine am1_pair_2e_rotate(ni_orb, nj_orb, U4, g_loc, g_cart)
implicit none
integer,intent(in) :: ni_orb, nj_orb
real*8,intent(in) :: U4(4, 4), g_loc(10, 10)
real*8,intent(out) :: g_cart(10, 10)

integer :: i, j, a, b, p, r, ni_p, nj_p
real*8 :: Tmat(10, 10), tmp(10, 10)

g_cart = 0.0D0
if (ni_orb == 1 .and. nj_orb == 1) then
    g_cart(1, 1) = g_loc(1, 1)
    return
end if

! Build 10x10 symmetric-pair transformation matrix T_{ij, ab}
Tmat = 0.0D0
p = 0
do i = 1, 4
    do j = 1, i
        p = p + 1
        r = 0
        do a = 1, 4
            do b = 1, a
                r = r + 1
                if (a == b) then
                    Tmat(p, r) = U4(i, a) * U4(j, a)
                else
                    Tmat(p, r) = U4(i, a) * U4(j, b) + U4(i, b) * U4(j, a)
                end if
            end do
        end do
    end do
end do

ni_p = (ni_orb * (ni_orb + 1)) / 2
nj_p = (nj_orb * (nj_orb + 1)) / 2

if (ni_p == 1 .and. nj_p == 10) then
    ! H - heavy: g_cart(1, 1:10) = g_loc(1, 1:10) * T^T
    do p = 1, 10
        g_cart(1, p) = dot_product(g_loc(1, 1:10), Tmat(p, 1:10))
    end do
else if (ni_p == 10 .and. nj_p == 1) then
    ! heavy - H: g_cart(1:10, 1) = T * g_loc(1:10, 1)
    do p = 1, 10
        g_cart(p, 1) = dot_product(Tmat(p, 1:10), g_loc(1:10, 1))
    end do
else
    ! heavy - heavy: g_cart = T * g_loc * T^T
    tmp = matmul(Tmat, g_loc)
    g_cart = matmul(tmp, transpose(Tmat))
end if
end subroutine


!!---- Compute AM1 core-core repulsion energy (eV) for an atom pair (ni, nj)
!!     at distance r_ang (Angstrom), given gab = (s_A s_A | s_B s_B) in eV.
subroutine am1_pair_core_rep(ni, nj, r_ang, zcore, alp, g1, g2, g3, gab, e_nn)
implicit none
integer,intent(in) :: ni, nj, zcore(107)
real*8,intent(in) :: r_ang, alp(107), g1(107, 4), g2(107, 4), g3(107, 4), gab
real*8,intent(out) :: e_nn

real*8 :: enuc, eni, enj, scale, gcorr, ax, zprod
integer :: ig

zprod = dble(zcore(ni) * zcore(nj))
enuc = zprod * gab
eni = exp(-alp(ni) * r_ang)
enj = exp(-alp(nj) * r_ang)
scale = eni + enj

! Special MNDO/AM1 N-H and O-H core repulsion term
if ((ni == 1 .and. (nj == 7 .or. nj == 8))) then
    scale = scale + (r_ang - 1.0D0) * enj
else if ((nj == 1 .and. (ni == 7 .or. ni == 8))) then
    scale = scale + (r_ang - 1.0D0) * eni
end if
e_nn = enuc * (1.0D0 + abs(scale))

! AM1 Gaussian core-core repulsion corrections
gcorr = 0.0D0
if ((ni == 5 .or. nj == 5) .and. &
    (ni == 1 .or. nj == 1 .or. ni == 6 .or. nj == 6 .or. ni == 9 .or. nj == 9 .or. &
     ni == 17 .or. nj == 17 .or. ni == 35 .or. nj == 35 .or. ni == 53 .or. nj == 53)) then
    ! Special Dewar AM1 B-H, B-C, and B-halogen pair Gaussians
    if (ni == 1 .or. nj == 1) then
        ax = 10.0D0 * (r_ang - 0.832586D0)**2
        if (ax <= 25.0D0) gcorr = gcorr + 0.412253D0 * exp(-ax)
        ax = 6.0D0 * (r_ang - 1.186220D0)**2
        if (ax <= 25.0D0) gcorr = gcorr - 0.149917D0 * exp(-ax)
    else if (ni == 6 .or. nj == 6) then
        ax = 8.0D0 * (r_ang - 1.063995D0)**2
        if (ax <= 25.0D0) gcorr = gcorr + 0.261751D0 * exp(-ax)
        ax = 5.0D0 * (r_ang - 1.936492D0)**2
        if (ax <= 25.0D0) gcorr = gcorr + 0.050275D0 * exp(-ax)
    else
        ax = 9.0D0 * (r_ang - 0.819351D0)**2
        if (ax <= 25.0D0) gcorr = gcorr + 0.359244D0 * exp(-ax)
        ax = 9.0D0 * (r_ang - 1.574414D0)**2
        if (ax <= 25.0D0) gcorr = gcorr + 0.074729D0 * exp(-ax)
    end if
    if (ni == 5) then
        do ig = 1, 4
            if (abs(g1(nj, ig)) > 0.0D0) then
                ax = g2(nj, ig) * (r_ang - g3(nj, ig))**2
                if (ax <= 25.0D0) gcorr = gcorr + g1(nj, ig) * exp(-ax)
            end if
        end do
    else
        do ig = 1, 4
            if (abs(g1(ni, ig)) > 0.0D0) then
                ax = g2(ni, ig) * (r_ang - g3(ni, ig))**2
                if (ax <= 25.0D0) gcorr = gcorr + g1(ni, ig) * exp(-ax)
            end if
        end do
    end if
else
    do ig = 1, 4
        if (abs(g1(ni, ig)) > 0.0D0) then
            ax = g2(ni, ig) * (r_ang - g3(ni, ig))**2
            if (ax <= 25.0D0) gcorr = gcorr + g1(ni, ig) * exp(-ax)
        end if
        if (abs(g1(nj, ig)) > 0.0D0) then
            ax = g2(nj, ig) * (r_ang - g3(nj, ig))**2
            if (ax <= 25.0D0) gcorr = gcorr + g1(nj, ig) * exp(-ax)
        end if
    end do
end if

e_nn = e_nn + (zprod / r_ang) * gcorr
end subroutine


!!---- Construct diagonal initial-guess alpha/beta density matrices Pa, Pb
!!     for AM1 NDDO SCF by distributing electrons uniformly across valence AOs.
!!     For RHF (is_uhf=.false.), dim_b = 1 and Pb is left unused.
subroutine am1_initial_density(natm, norb, dim_b, ao_start, ao_len, eleidx, zcore, nalpha, nbeta, is_uhf, Pa, Pb)
implicit none
integer,intent(in) :: natm, norb, dim_b, ao_start(natm), ao_len(natm), eleidx(natm), zcore(107)
integer,intent(in) :: nalpha, nbeta
logical,intent(in) :: is_uhf
real*8,intent(out) :: Pa(norb, norb), Pb(dim_b, dim_b)

integer :: i, a, mu
real*8 :: nelec_tot, z_sum, q_atm, p_diag, fac_a, fac_b, spin_bias

Pa = 0.0D0
if (is_uhf) Pb = 0.0D0
nelec_tot = dble(nalpha + nbeta)
z_sum = 0.0D0
do i = 1, natm
    z_sum = z_sum + dble(zcore(eleidx(i)))
end do

if (nelec_tot <= 0.0D0 .or. z_sum <= 0.0D0) return

fac_a = dble(nalpha) / nelec_tot
fac_b = dble(nbeta) / nelec_tot

do i = 1, natm
    ! Neutral atomic electron count shifted uniformly by net charge per atom
    q_atm = dble(zcore(eleidx(i))) + (nelec_tot - z_sum) / dble(natm)
    q_atm = max(0.0D0, min(dble(2 * ao_len(i)), q_atm))
    p_diag = q_atm / dble(ao_len(i))
    do a = 1, ao_len(i)
        mu = ao_start(i) + a - 1
        if (is_uhf) then
            ! Small site-dependent perturbation breaks exact alpha/beta symmetry if needed
            spin_bias = 1.0D-3 * dble(mod(mu, 2) * 2 - 1)
            Pa(mu, mu) = min(1.0D0, max(0.0D0, p_diag * fac_a + spin_bias))
            Pb(mu, mu) = min(1.0D0, max(0.0D0, p_diag * fac_b - spin_bias))
        else
            Pa(mu, mu) = 0.5D0 * p_diag
        end if
    end do
end do
end subroutine


!!---- Assemble the NDDO Fock matrix Fa (and Fb for UHF) from Hcore, 1-center
!!     two-electron parameters, compact in-core 2-center integral buffer W_pair,
!!     and alpha/beta density matrices Pa, Pb (for RHF, dim_b = 1 and Pb/Fb unused).
subroutine am1_build_fock(natm, norb, dim_b, ao_start, ao_len, eleidx, Hcore, &
                          gss, gsp, gpp, gp2, hsp, npair, pair_i, pair_j, pair_off, W_pair, &
                          Pa, Pb, Fa, Fb, is_uhf)
!$ use omp_lib
implicit none
integer,intent(in) :: natm, norb, dim_b, ao_start(natm), ao_len(natm), eleidx(natm)
integer*8,intent(in) :: npair, pair_off(max(1_8, npair))
integer,intent(in) :: pair_i(max(1_8, npair)), pair_j(max(1_8, npair))
real*8,intent(in) :: Hcore(norb, norb), W_pair(*)
real*8,intent(in) :: gss(107), gsp(107), gpp(107), gp2(107), hsp(107)
real*8,intent(in) :: Pa(norb, norb), Pb(dim_b, dim_b)
logical,intent(in) :: is_uhf
real*8,intent(out) :: Fa(norb, norb), Fb(dim_b, dim_b)

integer :: i, j, z_i, ia, ja, na, nb, a, b, c, d, mu, nu, ni_p, nj_p, p, q, nthr, tid
integer*8 :: ipair, off
integer :: pair_idx(4, 4)
real*8 :: hpp_i, pt_ss, pt_pp, pa_ss, pb_ss, val_j
real*8 :: J_i(10), J_j(10), K_a(4, 4), K_b(4, 4), w_val
real*8,allocatable :: P_pair(:,:), J_diag(:,:), J_thr(:,:,:)

Fa = Hcore
if (is_uhf) Fb = Hcore

! Pair index map (a >= b => 1..10)
p = 0
do a = 1, 4
    do b = 1, a
        p = p + 1
        pair_idx(a, b) = p
        pair_idx(b, a) = p
    end do
end do

! Pack symmetric total-density vector P_pair(1..10, i) with factor 2 on off-diagonals
allocate(P_pair(10, natm), J_diag(10, natm))
P_pair = 0.0D0
J_diag = 0.0D0
do i = 1, natm
    ia = ao_start(i)
    na = ao_len(i)
    p = 0
    do a = 1, na
        mu = ia + a - 1
        do b = 1, a
            nu = ia + b - 1
            p = p + 1
            if (is_uhf) then
                if (a == b) then
                    P_pair(p, i) = Pa(mu, nu) + Pb(mu, nu)
                else
                    P_pair(p, i) = 2.0D0 * (Pa(mu, nu) + Pb(mu, nu))
                end if
            else
                if (a == b) then
                    P_pair(p, i) = 2.0D0 * Pa(mu, nu)
                else
                    P_pair(p, i) = 4.0D0 * Pa(mu, nu)
                end if
            end if
        end do
    end do
end do

! ---- 1. One-center Coulomb and Exchange terms ----
do i = 1, natm
    z_i = eleidx(i)
    ia = ao_start(i)
    na = ao_len(i)
    if (na == 1) then
        if (is_uhf) then
            Fa(ia, ia) = Fa(ia, ia) + Pb(ia, ia) * gss(z_i)
            Fb(ia, ia) = Fb(ia, ia) + Pa(ia, ia) * gss(z_i)
        else
            Fa(ia, ia) = Fa(ia, ia) + Pa(ia, ia) * gss(z_i)
        end if
    else
        hpp_i = 0.5D0 * (gpp(z_i) - gp2(z_i))
        pa_ss = Pa(ia, ia)
        if (is_uhf) then
            pb_ss = Pb(ia, ia)
            pt_ss = pa_ss + pb_ss
            pt_pp = (Pa(ia+1, ia+1) + Pb(ia+1, ia+1)) + &
                    (Pa(ia+2, ia+2) + Pb(ia+2, ia+2)) + &
                    (Pa(ia+3, ia+3) + Pb(ia+3, ia+3))

            Fa(ia, ia) = Fa(ia, ia) + pb_ss * gss(z_i) + pt_pp * gsp(z_i) &
                       - (Pa(ia+1, ia+1) + Pa(ia+2, ia+2) + Pa(ia+3, ia+3)) * hsp(z_i)
            Fb(ia, ia) = Fb(ia, ia) + pa_ss * gss(z_i) + pt_pp * gsp(z_i) &
                       - (Pb(ia+1, ia+1) + Pb(ia+2, ia+2) + Pb(ia+3, ia+3)) * hsp(z_i)

            do a = 1, 3
                mu = ia + a
                Fa(mu, mu) = Fa(mu, mu) + pt_ss * gsp(z_i) - pa_ss * hsp(z_i) &
                           + Pb(mu, mu) * gpp(z_i) &
                           + (pt_pp - (Pa(mu, mu) + Pb(mu, mu))) * gp2(z_i) &
                           - ((Pa(ia+1, ia+1) + Pa(ia+2, ia+2) + Pa(ia+3, ia+3)) - Pa(mu, mu)) * hpp_i
                Fb(mu, mu) = Fb(mu, mu) + pt_ss * gsp(z_i) - pb_ss * hsp(z_i) &
                           + Pa(mu, mu) * gpp(z_i) &
                           + (pt_pp - (Pa(mu, mu) + Pb(mu, mu))) * gp2(z_i) &
                           - ((Pb(ia+1, ia+1) + Pb(ia+2, ia+2) + Pb(ia+3, ia+3)) - Pb(mu, mu)) * hpp_i
            end do

            do a = 1, 3
                mu = ia + a
                Fa(mu, ia) = Fa(mu, ia) + 2.0D0 * (Pa(mu, ia) + Pb(mu, ia)) * hsp(z_i) &
                           - Pa(mu, ia) * (hsp(z_i) + gsp(z_i))
                Fa(ia, mu) = Fa(mu, ia)
                Fb(mu, ia) = Fb(mu, ia) + 2.0D0 * (Pa(mu, ia) + Pb(mu, ia)) * hsp(z_i) &
                           - Pb(mu, ia) * (hsp(z_i) + gsp(z_i))
                Fb(ia, mu) = Fb(mu, ia)
            end do

            do a = 2, 3
                mu = ia + a
                do b = 1, a - 1
                    nu = ia + b
                    Fa(mu, nu) = Fa(mu, nu) + 2.0D0 * (Pa(mu, nu) + Pb(mu, nu)) * hpp_i &
                               - Pa(mu, nu) * (hpp_i + gp2(z_i))
                    Fa(nu, mu) = Fa(mu, nu)
                    Fb(mu, nu) = Fb(mu, nu) + 2.0D0 * (Pa(mu, nu) + Pb(mu, nu)) * hpp_i &
                               - Pb(mu, nu) * (hpp_i + gp2(z_i))
                    Fb(nu, mu) = Fb(mu, nu)
                end do
            end do
        else
            pt_ss = 2.0D0 * pa_ss
            pt_pp = 2.0D0 * (Pa(ia+1, ia+1) + Pa(ia+2, ia+2) + Pa(ia+3, ia+3))

            Fa(ia, ia) = Fa(ia, ia) + pa_ss * gss(z_i) + pt_pp * gsp(z_i) &
                       - 0.5D0 * pt_pp * hsp(z_i)

            do a = 1, 3
                mu = ia + a
                Fa(mu, mu) = Fa(mu, mu) + pt_ss * gsp(z_i) - pa_ss * hsp(z_i) &
                           + Pa(mu, mu) * gpp(z_i) &
                           + (pt_pp - 2.0D0 * Pa(mu, mu)) * gp2(z_i) &
                           - (0.5D0 * pt_pp - Pa(mu, mu)) * hpp_i
            end do

            do a = 1, 3
                mu = ia + a
                Fa(mu, ia) = Fa(mu, ia) + Pa(mu, ia) * (3.0D0 * hsp(z_i) - gsp(z_i))
                Fa(ia, mu) = Fa(mu, ia)
            end do

            do a = 2, 3
                mu = ia + a
                do b = 1, a - 1
                    nu = ia + b
                    Fa(mu, nu) = Fa(mu, nu) + Pa(mu, nu) * (3.0D0 * hpp_i - gp2(z_i))
                    Fa(nu, mu) = Fa(mu, nu)
                end do
            end do
        end if
    end if
end do

! ---- 2. Two-center Coulomb (adds to 1-center blocks) and Exchange (2-center blocks) ----
nthr = 1
!$ nthr = max(1, omp_get_max_threads())
allocate(J_thr(10, natm, nthr))
J_thr = 0.0D0

!$omp parallel default(shared) &
!$omp private(tid, ipair, i, j, ia, ja, na, nb, ni_p, nj_p, off, p, q, a, b, c, d, &
!$omp         J_i, J_j, K_a, K_b, w_val, val_j)
tid = 1
!$ tid = omp_get_thread_num() + 1
!$omp do schedule(dynamic, 32)
do ipair = 1_8, npair
    i = pair_i(ipair)
    j = pair_j(ipair)
    ia = ao_start(i)
    ja = ao_start(j)
    na = ao_len(i)
    nb = ao_len(j)
    ni_p = (na * (na + 1)) / 2
    nj_p = (nb * (nb + 1)) / 2
    off = pair_off(ipair)

    ! Coulomb accumulation onto thread-local J_thr
    J_i = 0.0D0
    J_j = 0.0D0
    do p = 1, ni_p
        val_j = 0.0D0
        do q = 1, nj_p
            w_val = W_pair(off + int((p - 1) * nj_p + (q - 1), 8))
            val_j = val_j + w_val * P_pair(q, j)
            J_j(q) = J_j(q) + w_val * P_pair(p, i)
        end do
        J_i(p) = val_j
    end do
    J_thr(1:ni_p, i, tid) = J_thr(1:ni_p, i, tid) + J_i(1:ni_p)
    J_thr(1:nj_p, j, tid) = J_thr(1:nj_p, j, tid) + J_j(1:nj_p)

    ! Exchange block F(mu in i, lam in j) -= sum_{nu in i, sig in j} P_spin(nu, sig) * (mu nu | lam sig)
    K_a = 0.0D0
    if (is_uhf) K_b = 0.0D0
    do a = 1, na
        do b = 1, na
            p = pair_idx(a, b)
            do c = 1, nb
                do d = 1, nb
                    q = pair_idx(c, d)
                    w_val = W_pair(off + int((p - 1) * nj_p + (q - 1), 8))
                    K_a(a, c) = K_a(a, c) + Pa(ia + b - 1, ja + d - 1) * w_val
                    if (is_uhf) K_b(a, c) = K_b(a, c) + Pb(ia + b - 1, ja + d - 1) * w_val
                end do
            end do
        end do
    end do
    do a = 1, na
        do c = 1, nb
            Fa(ia + a - 1, ja + c - 1) = Fa(ia + a - 1, ja + c - 1) - K_a(a, c)
            Fa(ja + c - 1, ia + a - 1) = Fa(ia + a - 1, ja + c - 1)
            if (is_uhf) then
                Fb(ia + a - 1, ja + c - 1) = Fb(ia + a - 1, ja + c - 1) - K_b(a, c)
                Fb(ja + c - 1, ia + a - 1) = Fb(ia + a - 1, ja + c - 1)
            end if
        end do
    end do
end do
!$omp end do
!$omp end parallel

do tid = 1, nthr
    do i = 1, natm
        do p = 1, 10
            J_diag(p, i) = J_diag(p, i) + J_thr(p, i, tid)
        end do
    end do
end do
deallocate(J_thr)

! Add accumulated two-center Coulomb terms to one-center Fock blocks
do i = 1, natm
    ia = ao_start(i)
    na = ao_len(i)
    p = 0
    do a = 1, na
        mu = ia + a - 1
        do b = 1, a
            nu = ia + b - 1
            p = p + 1
            Fa(mu, nu) = Fa(mu, nu) + J_diag(p, i)
            if (mu /= nu) Fa(nu, mu) = Fa(mu, nu)
            if (is_uhf) then
                Fb(mu, nu) = Fb(mu, nu) + J_diag(p, i)
                if (mu /= nu) Fb(nu, mu) = Fb(mu, nu)
            end if
        end do
    end do
end do

deallocate(P_pair, J_diag)
end subroutine


!!---- Integral-direct NDDO Fock matrix builder for large systems where storing
!!     W_pair would exceed memory budget. Recomputes exact 2-center NDDO integrals
!!     on the fly with OpenMP parallelism and lossless 1e-11 density screening on
!!     distant two-center exchange blocks (exact long-range Coulomb is retained).
subroutine am1_build_fock_direct(natm, norb, dim_b, ao_start, ao_len, eleidx, xyz_bohr, Hcore, &
                                 norb_ele, dd, qq, am, ad, aq, gss, gsp, gpp, gp2, hsp, &
                                 Pa, Pb, Fa, Fb, is_uhf)
!$ use omp_lib
implicit none
integer,intent(in) :: natm, norb, dim_b, ao_start(natm), ao_len(natm), eleidx(natm), norb_ele(107)
real*8,intent(in) :: xyz_bohr(3, natm), Hcore(norb, norb)
real*8,intent(in) :: dd(107), qq(107), am(107), ad(107), aq(107)
real*8,intent(in) :: gss(107), gsp(107), gpp(107), gp2(107), hsp(107)
real*8,intent(in) :: Pa(norb, norb), Pb(dim_b, dim_b)
logical,intent(in) :: is_uhf
real*8,intent(out) :: Fa(norb, norb), Fb(dim_b, dim_b)

real*8,parameter :: ev_au = 27.211386245988D0
real*8,parameter :: p_screen = 1.0D-11
integer :: i, j, z_i, z_j, ia, ja, na, nb, a, b, c, d, mu, nu, ni_p, nj_p, p, q, nthr, tid
integer :: pair_idx(4, 4)
real*8 :: hpp_i, pt_ss, pt_pp, pa_ss, pb_ss, val_j, p_blk_max
real*8 :: vec_bohr(3), r_bohr, U4(4, 4), g_loc(10, 10), g_cart(10, 10)
real*8 :: J_i(10), J_j(10), K_a(4, 4), K_b(4, 4), w_val
real*8,allocatable :: P_pair(:,:), J_diag(:,:), J_thr(:,:,:)

!$omp parallel do default(shared) private(nu, mu)
do nu = 1, norb
    do mu = 1, norb
        Fa(mu, nu) = Hcore(mu, nu)
    end do
end do
!$omp end parallel do
if (is_uhf) then
    !$omp parallel do default(shared) private(nu, mu)
    do nu = 1, norb
        do mu = 1, norb
            Fb(mu, nu) = Hcore(mu, nu)
        end do
    end do
    !$omp end parallel do
end if

p = 0
do a = 1, 4
    do b = 1, a
        p = p + 1
        pair_idx(a, b) = p
        pair_idx(b, a) = p
    end do
end do

allocate(P_pair(10, natm), J_diag(10, natm))
P_pair = 0.0D0
J_diag = 0.0D0
do i = 1, natm
    ia = ao_start(i)
    na = ao_len(i)
    p = 0
    do a = 1, na
        mu = ia + a - 1
        do b = 1, a
            nu = ia + b - 1
            p = p + 1
            if (is_uhf) then
                if (a == b) then
                    P_pair(p, i) = Pa(mu, nu) + Pb(mu, nu)
                else
                    P_pair(p, i) = 2.0D0 * (Pa(mu, nu) + Pb(mu, nu))
                end if
            else
                if (a == b) then
                    P_pair(p, i) = 2.0D0 * Pa(mu, nu)
                else
                    P_pair(p, i) = 4.0D0 * Pa(mu, nu)
                end if
            end if
        end do
    end do
end do

! ---- 1. One-center Coulomb and Exchange terms ----
do i = 1, natm
    z_i = eleidx(i)
    ia = ao_start(i)
    na = ao_len(i)
    if (na == 1) then
        if (is_uhf) then
            Fa(ia, ia) = Fa(ia, ia) + Pb(ia, ia) * gss(z_i)
            Fb(ia, ia) = Fb(ia, ia) + Pa(ia, ia) * gss(z_i)
        else
            Fa(ia, ia) = Fa(ia, ia) + Pa(ia, ia) * gss(z_i)
        end if
    else
        hpp_i = 0.5D0 * (gpp(z_i) - gp2(z_i))
        pa_ss = Pa(ia, ia)
        if (is_uhf) then
            pb_ss = Pb(ia, ia)
            pt_ss = pa_ss + pb_ss
            pt_pp = (Pa(ia+1, ia+1) + Pb(ia+1, ia+1)) + &
                    (Pa(ia+2, ia+2) + Pb(ia+2, ia+2)) + &
                    (Pa(ia+3, ia+3) + Pb(ia+3, ia+3))

            Fa(ia, ia) = Fa(ia, ia) + pb_ss * gss(z_i) + pt_pp * gsp(z_i) &
                       - (Pa(ia+1, ia+1) + Pa(ia+2, ia+2) + Pa(ia+3, ia+3)) * hsp(z_i)
            Fb(ia, ia) = Fb(ia, ia) + pa_ss * gss(z_i) + pt_pp * gsp(z_i) &
                       - (Pb(ia+1, ia+1) + Pb(ia+2, ia+2) + Pb(ia+3, ia+3)) * hsp(z_i)

            do a = 1, 3
                mu = ia + a
                Fa(mu, mu) = Fa(mu, mu) + pt_ss * gsp(z_i) - pa_ss * hsp(z_i) &
                           + Pb(mu, mu) * gpp(z_i) &
                           + (pt_pp - (Pa(mu, mu) + Pb(mu, mu))) * gp2(z_i) &
                           - ((Pa(ia+1, ia+1) + Pa(ia+2, ia+2) + Pa(ia+3, ia+3)) - Pa(mu, mu)) * hpp_i
                Fb(mu, mu) = Fb(mu, mu) + pt_ss * gsp(z_i) - pb_ss * hsp(z_i) &
                           + Pa(mu, mu) * gpp(z_i) &
                           + (pt_pp - (Pa(mu, mu) + Pb(mu, mu))) * gp2(z_i) &
                           - ((Pb(ia+1, ia+1) + Pb(ia+2, ia+2) + Pb(ia+3, ia+3)) - Pb(mu, mu)) * hpp_i
            end do

            do a = 1, 3
                mu = ia + a
                Fa(mu, ia) = Fa(mu, ia) + 2.0D0 * (Pa(mu, ia) + Pb(mu, ia)) * hsp(z_i) &
                           - Pa(mu, ia) * (hsp(z_i) + gsp(z_i))
                Fa(ia, mu) = Fa(mu, ia)
                Fb(mu, ia) = Fb(mu, ia) + 2.0D0 * (Pa(mu, ia) + Pb(mu, ia)) * hsp(z_i) &
                           - Pb(mu, ia) * (hsp(z_i) + gsp(z_i))
                Fb(ia, mu) = Fb(mu, ia)
            end do

            do a = 2, 3
                mu = ia + a
                do b = 1, a - 1
                    nu = ia + b
                    Fa(mu, nu) = Fa(mu, nu) + 2.0D0 * (Pa(mu, nu) + Pb(mu, nu)) * hpp_i &
                               - Pa(mu, nu) * (hpp_i + gp2(z_i))
                    Fa(nu, mu) = Fa(mu, nu)
                    Fb(mu, nu) = Fb(mu, nu) + 2.0D0 * (Pa(mu, nu) + Pb(mu, nu)) * hpp_i &
                               - Pb(mu, nu) * (hpp_i + gp2(z_i))
                    Fb(nu, mu) = Fb(mu, nu)
                end do
            end do
        else
            pt_ss = 2.0D0 * pa_ss
            pt_pp = 2.0D0 * (Pa(ia+1, ia+1) + Pa(ia+2, ia+2) + Pa(ia+3, ia+3))

            Fa(ia, ia) = Fa(ia, ia) + pa_ss * gss(z_i) + pt_pp * gsp(z_i) &
                       - 0.5D0 * pt_pp * hsp(z_i)

            do a = 1, 3
                mu = ia + a
                Fa(mu, mu) = Fa(mu, mu) + pt_ss * gsp(z_i) - pa_ss * hsp(z_i) &
                           + Pa(mu, mu) * gpp(z_i) &
                           + (pt_pp - 2.0D0 * Pa(mu, mu)) * gp2(z_i) &
                           - (0.5D0 * pt_pp - Pa(mu, mu)) * hpp_i
            end do

            do a = 1, 3
                mu = ia + a
                Fa(mu, ia) = Fa(mu, ia) + Pa(mu, ia) * (3.0D0 * hsp(z_i) - gsp(z_i))
                Fa(ia, mu) = Fa(mu, ia)
            end do

            do a = 2, 3
                mu = ia + a
                do b = 1, a - 1
                    nu = ia + b
                    Fa(mu, nu) = Fa(mu, nu) + Pa(mu, nu) * (3.0D0 * hpp_i - gp2(z_i))
                    Fa(nu, mu) = Fa(mu, nu)
                end do
            end do
        end if
    end if
end do

! ---- 2. Direct two-center Coulomb and Exchange over atom pairs (i < j) ----
nthr = 1
!$ nthr = max(1, omp_get_max_threads())
allocate(J_thr(10, natm, nthr))
J_thr = 0.0D0

!$omp parallel default(shared) &
!$omp private(tid, i, j, z_i, z_j, ia, ja, na, nb, ni_p, nj_p, vec_bohr, r_bohr, U4, g_loc, g_cart, &
!$omp         p, q, a, b, c, d, J_i, J_j, K_a, K_b, w_val, val_j, p_blk_max)
tid = 1
!$ tid = omp_get_thread_num() + 1
!$omp do schedule(dynamic, 4)
do i = 1, natm - 1
    z_i = eleidx(i)
    ia = ao_start(i)
    na = ao_len(i)
    ni_p = (na * (na + 1)) / 2
    do j = i + 1, natm
        z_j = eleidx(j)
        ja = ao_start(j)
        nb = ao_len(j)
        nj_p = (nb * (nb + 1)) / 2

        vec_bohr(:) = xyz_bohr(:, j) - xyz_bohr(:, i)
        r_bohr = sqrt(vec_bohr(1)*vec_bohr(1) + vec_bohr(2)*vec_bohr(2) + vec_bohr(3)*vec_bohr(3))
        call am1_build_local_frame(vec_bohr, U4)
        call am1_pair_2e_local(z_i, z_j, r_bohr, norb_ele, dd, qq, am, ad, aq, ev_au, g_loc)
        call am1_pair_2e_rotate(na, nb, U4, g_loc, g_cart)

        ! Exact two-center Coulomb accumulation onto thread-local J_thr
        J_i = 0.0D0
        J_j = 0.0D0
        do p = 1, ni_p
            val_j = 0.0D0
            do q = 1, nj_p
                w_val = g_cart(p, q)
                val_j = val_j + w_val * P_pair(q, j)
                J_j(q) = J_j(q) + w_val * P_pair(p, i)
            end do
            J_i(p) = val_j
        end do
        J_thr(1:ni_p, i, tid) = J_thr(1:ni_p, i, tid) + J_i(1:ni_p)
        J_thr(1:nj_p, j, tid) = J_thr(1:nj_p, j, tid) + J_j(1:nj_p)

        ! Screen distant negligible two-center exchange blocks (< 1e-11)
        p_blk_max = 0.0D0
        do c = 1, nb
            do a = 1, na
                if (abs(Pa(ia + a - 1, ja + c - 1)) > p_blk_max) &
                    p_blk_max = abs(Pa(ia + a - 1, ja + c - 1))
                if (is_uhf) then
                    if (abs(Pb(ia + a - 1, ja + c - 1)) > p_blk_max) &
                        p_blk_max = abs(Pb(ia + a - 1, ja + c - 1))
                end if
            end do
        end do
        if (p_blk_max <= p_screen) cycle

        K_a = 0.0D0
        if (is_uhf) K_b = 0.0D0
        do a = 1, na
            do b = 1, na
                p = pair_idx(a, b)
                do c = 1, nb
                    do d = 1, nb
                        q = pair_idx(c, d)
                        w_val = g_cart(p, q)
                        K_a(a, c) = K_a(a, c) + Pa(ia + b - 1, ja + d - 1) * w_val
                        if (is_uhf) K_b(a, c) = K_b(a, c) + Pb(ia + b - 1, ja + d - 1) * w_val
                    end do
                end do
            end do
        end do
        do a = 1, na
            do c = 1, nb
                Fa(ia + a - 1, ja + c - 1) = Fa(ia + a - 1, ja + c - 1) - K_a(a, c)
                Fa(ja + c - 1, ia + a - 1) = Fa(ia + a - 1, ja + c - 1)
                if (is_uhf) then
                    Fb(ia + a - 1, ja + c - 1) = Fb(ia + a - 1, ja + c - 1) - K_b(a, c)
                    Fb(ja + c - 1, ia + a - 1) = Fb(ia + a - 1, ja + c - 1)
                end if
            end do
        end do
    end do
end do
!$omp end do
!$omp end parallel

do tid = 1, nthr
    do i = 1, natm
        do p = 1, 10
            J_diag(p, i) = J_diag(p, i) + J_thr(p, i, tid)
        end do
    end do
end do
deallocate(J_thr)

do i = 1, natm
    ia = ao_start(i)
    na = ao_len(i)
    p = 0
    do a = 1, na
        mu = ia + a - 1
        do b = 1, a
            nu = ia + b - 1
            p = p + 1
            Fa(mu, nu) = Fa(mu, nu) + J_diag(p, i)
            if (mu /= nu) Fa(nu, mu) = Fa(mu, nu)
            if (is_uhf) then
                Fb(mu, nu) = Fb(mu, nu) + J_diag(p, i)
                if (mu /= nu) Fb(nu, mu) = Fb(mu, nu)
            end if
        end do
    end do
end do

deallocate(P_pair, J_diag)
end subroutine


!!---- Pack symmetric Fock matrix F into upper-triangular vector F_pk(ntri)
!!     and antisymmetric commutator E = F*P - P*F into strictly upper-triangular
!!     vector E_pk(nstrict) for low-memory DIIS storage.
subroutine am1_diis_pack(norb, ntri, nstrict, F_mat, E_mat, F_pk, E_pk)
implicit none
integer,intent(in) :: norb
integer*8,intent(in) :: ntri, nstrict
real*8,intent(in) :: F_mat(norb, norb), E_mat(norb, norb)
real*8,intent(out) :: F_pk(ntri), E_pk(nstrict)

integer :: i, j
integer*8 :: base_f, base_e

!$omp parallel do default(shared) private(j, i, base_f, base_e) schedule(dynamic, 32)
do j = 1, norb
    base_f = (int(j - 1, 8) * int(j, 8)) / 2_8
    do i = 1, j
        F_pk(base_f + int(i, 8)) = F_mat(i, j)
    end do
    if (j > 1) then
        base_e = (int(j - 1, 8) * int(j - 2, 8)) / 2_8
        do i = 1, j - 1
            E_pk(base_e + int(i, 8)) = E_mat(i, j)
        end do
    end if
end do
!$omp end parallel do
end subroutine


!!---- Pulay DIIS Fock extrapolation using packed upper-triangular Fock and
!!     strictly upper-triangular antisymmetric commutator history vectors.
!!     Solves the (m+1)x(m+1) DIIS linear system via LAPACK DGESV.
subroutine am1_diis_extrap_packed(norb, ntri, nstrict, max_diis, nvec, F_hist, E_hist, F_out, ok)
implicit none
integer,intent(in) :: norb, max_diis, nvec
integer*8,intent(in) :: ntri, nstrict
real*8,intent(in) :: F_hist(ntri, max_diis), E_hist(nstrict, max_diis)
real*8,intent(inout) :: F_out(norb, norb)
logical,intent(out) :: ok

integer :: i, j, k, m, info, ipiv(max_diis + 1)
integer*8 :: idx, base_f
real*8 :: Bmat(max_diis + 1, max_diis + 1), rhs(max_diis + 1), bscale, dotv, val

ok = .false.
if (nvec < 2) return
m = nvec + 1
Bmat = 0.0D0
rhs = 0.0D0

bscale = 0.0D0
do i = 1, nvec
    do j = 1, i
        dotv = 0.0D0
        if (norb > 1) then
            !$omp parallel do default(shared) private(idx) reduction(+:dotv)
            do idx = 1_8, nstrict
                dotv = dotv + E_hist(idx, i) * E_hist(idx, j)
            end do
            !$omp end parallel do
        end if
        Bmat(i, j) = 2.0D0 * dotv
        Bmat(j, i) = Bmat(i, j)
    end do
    bscale = max(bscale, abs(Bmat(i, i)))
end do
if (bscale < 1.0D-28) return

! Normalize B-matrix for numerical stability
Bmat(1:nvec, 1:nvec) = Bmat(1:nvec, 1:nvec) / bscale
do i = 1, nvec
    Bmat(i, m) = -1.0D0
    Bmat(m, i) = -1.0D0
end do
Bmat(m, m) = 0.0D0
rhs(m) = -1.0D0

call dgesv(m, 1, Bmat(1:m, 1:m), m, ipiv(1:m), rhs(1:m), m, info)
if (info /= 0) return
if (any(abs(rhs(1:nvec)) > 50.0D0)) return

! Unpack extrapolated symmetric Fock matrix directly into F_out
!$omp parallel do default(shared) private(j, i, k, base_f, val) schedule(dynamic, 32)
do j = 1, norb
    base_f = (int(j - 1, 8) * int(j, 8)) / 2_8
    do i = 1, j
        val = 0.0D0
        do k = 1, nvec
            val = val + rhs(k) * F_hist(base_f + int(i, 8), k)
        end do
        F_out(i, j) = val
        if (i /= j) F_out(j, i) = val
    end do
end do
!$omp end parallel do
ok = .true.
end subroutine


!!---- Symmetric matrix eigensolver wrapper using LAPACK DSYEVD with graceful
!!     low-memory fallback to DSYEV when DSYEVD's O(2*n^2) workspace cannot
!!     be allocated or would overflow 32-bit integer lwork.
subroutine am1_diag_sym(n, A_in, evals, evecs, info)
implicit none
integer,intent(in) :: n
real*8,intent(in) :: A_in(n, n)
real*8,intent(out) :: evals(n), evecs(n, n)
integer,intent(out) :: info

integer :: i, j, lwork, liwork, ialloc
real*8 :: work_q(1)
integer :: iwork_q(1)
real*8,allocatable :: work(:)
integer,allocatable :: iwork(:)

!$omp parallel do default(shared) private(j, i)
do j = 1, n
    do i = 1, n
        evecs(i, j) = A_in(i, j)
    end do
end do
!$omp end parallel do

lwork = -1
liwork = -1
call dsyevd('V', 'U', n, evecs, n, evals, work_q, lwork, iwork_q, liwork, info)
if (info == 0 .and. work_q(1) < 2.0D9) then
    lwork = max(1, int(work_q(1)) + 1)
    liwork = max(1, iwork_q(1) + 1)
    allocate(work(lwork), iwork(liwork), stat=ialloc)
    if (ialloc == 0) then
        call dsyevd('V', 'U', n, evecs, n, evals, work, lwork, iwork, liwork, info)
        deallocate(work, iwork)
        if (info == 0) return
    else
        if (allocated(work)) deallocate(work)
        if (allocated(iwork)) deallocate(iwork)
    end if
end if

! Low-memory fallback to classic DSYEV (O(3*n) workspace)
!$omp parallel do default(shared) private(j, i)
do j = 1, n
    do i = 1, n
        evecs(i, j) = A_in(i, j)
    end do
end do
!$omp end parallel do
lwork = max(1, 3 * n)
allocate(work(lwork), stat=ialloc)
if (ialloc /= 0) then
    info = -999
    return
end if
call dsyev('V', 'U', n, evecs, n, evals, work, lwork, info)
deallocate(work)
end subroutine
