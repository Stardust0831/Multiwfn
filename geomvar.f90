!!==============================================================================
!! General Molecular Geometry Optimizer for Multiwfn
!!
!! Decoupled from specific potential energy surfaces: all force-field energy
!! and analytical Cartesian force routines reside in forcefield.f90
!! (module forcefield_mod).
!!
!! Optimization algorithms:
!!   1. L-BFGS (default, two-loop recursion + Armijo backtracking line search)
!!   2. Conjugate Gradient (Polak-Ribiere+ with automatic restart & line search)
!!   3. Steepest Descent (Barzilai-Borwein adaptive backtracking line search)
!!   4. FIRE (Fast Inertial Relaxation Engine, Bitzek et al., PRL 2006)
!!
!! Features:
!!   - Works seamlessly for 0D isolated molecules and fixed-cell 1D/2D/3D PBC
!!   - Frozen-atom constraints, convergence presets/custom thresholds
!!   - Optimization trajectory export (opt_traj.xyz) and in-memory update
!!   - Pure core module (geomopt_mod) and callable entry point
!!     (geomopt_run_core) decoupled from defvar/GUI
!!
!! Fortran 2008 compliant, OpenMP safe.
!!==============================================================================

module geomopt_mod
use forcefield_mod
implicit none

! General optimizer control settings
type :: opt_ctrl_t
    integer :: imethod = 1           ! 1 = UFF, 2 = MMFF94, 3 = MMFF94s, 4 = GAFF, 5 = GAFF2
    integer :: ialgo = 1             ! 1 = L-BFGS, 2 = CG (PR+), 3 = SD, 4 = FIRE
    integer :: iconv_preset = 2      ! 1 = Loose, 2 = Normal, 3 = Tight, 4 = Custom
    integer :: max_cyc = 1000
    integer :: lbfgs_m = 10
    real(wp) :: tol_fmax = 4.5D-4    ! Hartree / Bohr
    real(wp) :: tol_frms = 3.0D-4    ! Hartree / Bohr
    real(wp) :: tol_dxmax = 1.8D-3   ! Bohr
    real(wp) :: max_step_bohr = 0.25_wp / b2a_ff
    real(wp) :: vdw_rcut_ang = 9.0_wp
    integer :: chgnet_int = 0
    logical :: use_qeq = .true.
    logical :: use_gaff_chg = .true.
    logical :: save_traj = .false.
    logical :: verbose = .true.
    character(len=200) :: traj_file = "opt_traj.xyz"
end type opt_ctrl_t

! Method-agnostic optimization result summary
type :: opt_res_t
    logical :: converged = .false.
    integer :: ncyc = 0
    integer :: nfeval = 0
    integer :: ierr = 0
    real(wp) :: e_init_au = 0.0_wp
    real(wp) :: e_final_au = 0.0_wp
    real(wp) :: fmax_final = 0.0_wp
    real(wp) :: frms_final = 0.0_wp
    real(wp) :: dxmax_final = 0.0_wp
    real(wp) :: de_final = 0.0_wp
    real(wp) :: rmsd_ang = 0.0_wp
end type opt_res_t

contains


!!---- Compute max atomic displacement norm over all atoms
pure real(wp) function max_atom_norm(natm, vec3)
implicit none
integer, intent(in) :: natm
real(wp), intent(in) :: vec3(3, natm)
integer :: i
real(wp) :: d2, dmax2
dmax2 = 0.0_wp
do i = 1, natm
    d2 = vec3(1, i)**2 + vec3(2, i)**2 + vec3(3, i)**2
    if (d2 > dmax2) dmax2 = d2
end do
max_atom_norm = sqrt(dmax2)
end function max_atom_norm


!!---- Compute convergence metrics over free (unfrozen) atoms
subroutine compute_opt_metrics(natm, grad_au, dx_bohr, is_frozen, fmax, frms, dxmax)
implicit none
integer, intent(in) :: natm
real(wp), intent(in) :: grad_au(3, natm), dx_bohr(3, natm)
logical, intent(in) :: is_frozen(natm)
real(wp), intent(out) :: fmax, frms, dxmax
integer :: i, k, nfree
real(wp) :: g2sum, av, dv

fmax = 0.0_wp; g2sum = 0.0_wp; dxmax = 0.0_wp; nfree = 0
do i = 1, natm
    if (is_frozen(i)) cycle
    nfree = nfree + 1
    do k = 1, 3
        av = abs(grad_au(k, i))
        if (av > fmax) fmax = av
        g2sum = g2sum + av * av
        dv = abs(dx_bohr(k, i))
        if (dv > dxmax) dxmax = dv
    end do
end do
if (nfree > 0) then
    frms = sqrt(g2sum / real(3 * nfree, wp))
else
    frms = 0.0_wp
end if
end subroutine compute_opt_metrics


!!---- Safeguarded Armijo backtracking line search with quadratic interpolation,
!!     optional CG secant expansion, and maximum per-atom step clamping.
subroutine opt_line_search(ctrl, ff, natm, is_frozen, x, e0, g0, p, alpha_in, &
                           x_new, e_new, g_new, alpha_out, nfeval, ls_ok, ierr)
implicit none
type(opt_ctrl_t), intent(in) :: ctrl
type(ff_engine_t), intent(inout) :: ff
integer, intent(in) :: natm
logical, intent(in) :: is_frozen(natm)
real(wp), intent(in) :: x(3, natm), e0, g0(3, natm), p(3, natm), alpha_in
real(wp), intent(out) :: x_new(3, natm), e_new, g_new(3, natm), alpha_out
integer, intent(inout) :: nfeval
logical, intent(out) :: ls_ok
integer, intent(out) :: ierr

real(wp), parameter :: c1_armijo = 1.0D-4
integer, parameter :: max_ls = 18
integer :: it
real(wp) :: dg, pmax, alpha, alpha_q, denom, e_best, alpha_best
real(wp) :: x_best(3, natm), g_best(3, natm)
logical :: have_better

ls_ok = .false.; ierr = 0
dg = sum(g0 * p)
if (dg >= 0.0_wp) then
    x_new = x; e_new = e0; g_new = g0; alpha_out = 0.0_wp
    return
end if

alpha = alpha_in
pmax = max_atom_norm(natm, p)
if (pmax <= 1.0D-16) then
    x_new = x; e_new = e0; g_new = g0; alpha_out = 0.0_wp
    return
end if
if (alpha * pmax > ctrl%max_step_bohr) alpha = ctrl%max_step_bohr / pmax

have_better = .false.
e_best = e0
alpha_best = 0.0_wp

do it = 1, max_ls
    x_new = x + alpha * p
    call ff_eval_energy_grad(ff, x_new, is_frozen, e_new, g_new, ierr)
    nfeval = nfeval + 1
    if (ierr /= 0) return

    if (e_new < e_best) then
        have_better = .true.
        e_best = e_new
        alpha_best = alpha
        x_best = x_new
        g_best = g_new
    end if

    if (e_new <= e0 + c1_armijo * alpha * dg) then
        ! For CG (ialgo == 2), if step undershot (still steep downhill slope), try one
        ! safeguarded secant step to better satisfy Wolfe curvature and preserve conjugacy
        if (ctrl%ialgo == 2 .and. it == 1) then
            denom = dg - sum(g_new * p)
            if (sum(g_new * p) < 0.25_wp * dg) then
                if (denom > 1.0D-16) then
                    alpha_q = alpha * dg / denom
                else
                    alpha_q = 4.0_wp * alpha
                end if
                alpha_q = max(1.25_wp * alpha, min(5.0_wp * alpha, alpha_q))
                if (alpha_q * pmax > ctrl%max_step_bohr) alpha_q = ctrl%max_step_bohr / pmax
                if (alpha_q > 1.1_wp * alpha) then
                    x_best = x + alpha_q * p
                    call ff_eval_energy_grad(ff, x_best, is_frozen, e_best, g_best, ierr)
                    nfeval = nfeval + 1
                    if (ierr /= 0) return
                    if (e_best < e_new .and. e_best <= e0 + c1_armijo * alpha_q * dg) then
                        x_new = x_best; e_new = e_best; g_new = g_best; alpha = alpha_q
                    end if
                end if
            end if
        end if
        alpha_out = alpha
        ls_ok = .true.
        return
    end if

    ! Safeguarded quadratic interpolation
    denom = 2.0_wp * (e_new - e0 - dg * alpha)
    if (denom > 1.0D-16) then
        alpha_q = -dg * alpha * alpha / denom
        alpha = max(0.1_wp * alpha, min(0.5_wp * alpha, alpha_q))
    else
        alpha = 0.5_wp * alpha
    end if
    if (alpha * pmax < 1.0D-11) exit
end do

if (have_better) then
    x_new = x_best; e_new = e_best; g_new = g_best
    alpha_out = alpha_best; ls_ok = .true.
else
    x_new = x; e_new = e0; g_new = g0; alpha_out = 0.0_wp; ls_ok = .false.
end if
end subroutine opt_line_search


!!---- Map atomic number Z (1..103) to 2-character element symbol
pure function eleidx_to_sym(z) result(s)
implicit none
integer, intent(in) :: z
character(len=2) :: s
character(len=2), parameter :: sym(103) = (/ &
    "H ","He","Li","Be","B ","C ","N ","O ","F ","Ne", &
    "Na","Mg","Al","Si","P ","S ","Cl","Ar","K ","Ca", &
    "Sc","Ti","V ","Cr","Mn","Fe","Co","Ni","Cu","Zn", &
    "Ga","Ge","As","Se","Br","Kr","Rb","Sr","Y ","Zr", &
    "Nb","Mo","Tc","Ru","Rh","Pd","Ag","Cd","In","Sn", &
    "Sb","Te","I ","Xe","Cs","Ba","La","Ce","Pr","Nd", &
    "Pm","Sm","Eu","Gd","Tb","Dy","Ho","Er","Tm","Yb", &
    "Lu","Hf","Ta","W ","Re","Os","Ir","Pt","Au","Hg", &
    "Tl","Pb","Bi","Po","At","Rn","Fr","Ra","Ac","Th", &
    "Pa","U ","Np","Pu","Am","Cm","Bk","Cf","Es","Fm", &
    "Md","No","Lr" /)
if (z >= 1 .and. z <= 103) then
    s = sym(z)
else
    s = "X "
end if
end function eleidx_to_sym


!!---- Write one frame of optimization trajectory in standard XYZ format (Angstrom)
subroutine write_traj_frame(iu, natm, eleidx, xyz_bohr, icyc, e_au, e_kcal)
implicit none
integer, intent(in) :: iu, natm, eleidx(natm), icyc
real(wp), intent(in) :: xyz_bohr(3, natm), e_au, e_kcal
integer :: i

write(iu, "(i0)") natm
write(iu, "('Cycle ',i6,'  E = ',f18.10,' a.u. (',f14.6,' kcal/mol)')") icyc, e_au, e_kcal
do i = 1, natm
    write(iu, "(a2,3f16.8)") eleidx_to_sym(eleidx(i)), &
          xyz_bohr(1, i)*b2a_ff, xyz_bohr(2, i)*b2a_ff, xyz_bohr(3, i)*b2a_ff
end do
end subroutine write_traj_frame


!!---- Master geometry optimization driver (L-BFGS, CG, SD, FIRE)
subroutine geomopt_driver(ctrl, ff, natm, eleidx, is_frozen, xyz_bohr, res)
implicit none
type(opt_ctrl_t), intent(in) :: ctrl
type(ff_engine_t), intent(inout) :: ff
integer, intent(in) :: natm, eleidx(natm)
logical, intent(in) :: is_frozen(natm)
real(wp), intent(inout) :: xyz_bohr(3, natm)
type(opt_res_t), intent(out) :: res

integer :: icyc, nfeval, ierr, nfree, i, m_mem, nhist, head, j, k_slot, cg_rst, n_pos
integer :: iu_traj, n_fail_ls
real(wp) :: e_cur, e_new, de, fmax, frms, dxmax, alpha0, alpha_act, alpha_prev
real(wp) :: dg, dg_prev, g2_old, beta_pr, gamma_h0, sy, yy, ss, pmax
real(wp) :: dt_fire, dt_max, dt_min, a_fire, a_start, f_inc, f_dec, f_alpha, p_fire, vnorm, fnorm
real(wp) :: rmsd2
logical :: ls_ok, conv_now, traj_open

real(wp), allocatable :: x_init(:,:), g_cur(:,:), g_new(:,:), x_new(:,:), dx(:,:), p_dir(:,:)
real(wp), allocatable :: vel(:,:), s_hist(:,:,:), y_hist(:,:,:), rho_hist(:), alpha_q(:), q_vec(:,:)

res = opt_res_t()
nfree = count(.not. is_frozen)
if (nfree == 0) then
    res%ierr = 7 ! All atoms frozen
    return
end if

allocate(x_init(3, natm), g_cur(3, natm), g_new(3, natm), x_new(3, natm), dx(3, natm), p_dir(3, natm))
x_init = xyz_bohr
dx = 0.0_wp
nfeval = 0

! Initial energy & gradient evaluation
call ff_eval_energy_grad(ff, xyz_bohr, is_frozen, e_cur, g_cur, ierr)
nfeval = nfeval + 1
if (ierr /= 0) then
    res%ierr = ierr
    deallocate(x_init, g_cur, g_new, x_new, dx, p_dir)
    return
end if

res%e_init_au = e_cur
call compute_opt_metrics(natm, g_cur, dx, is_frozen, fmax, frms, dxmax)

traj_open = .false.
iu_traj = 77
if (ctrl%save_traj) then
    open(unit=iu_traj, file=trim(ctrl%traj_file), status="replace", action="write", iostat=ierr)
    if (ierr == 0) then
        traj_open = .true.
        call write_traj_frame(iu_traj, natm, eleidx, xyz_bohr, 0, e_cur, e_cur * au2kcal_ff)
    end if
end if

if (ctrl%verbose) then
    write(*,*)
    write(*,"(a)") " Note: All quantities below are in atomic units (Hartree, Bohr)"
    write(*,"(a)") " Cycle    Energy (a.u.)         dE         Fmax         Frms       StepMax"
    write(*,"(a)") " --------------------------------------------------------------------------"
    write(*,"(1x,i5,1x,f16.8,13x,1x,es12.4,1x,es12.4)") 0, e_cur, fmax, frms
end if

! Already converged at cycle 0?
if (fmax <= ctrl%tol_fmax .and. frms <= ctrl%tol_frms) then
    res%converged = .true.
    res%ncyc = 0
    res%nfeval = nfeval
    res%e_final_au = e_cur
    res%fmax_final = fmax
    res%frms_final = frms
    res%dxmax_final = 0.0_wp
    res%de_final = 0.0_wp
    res%rmsd_ang = 0.0_wp
    if (traj_open) close(iu_traj)
    deallocate(x_init, g_cur, g_new, x_new, dx, p_dir)
    return
end if

! Algorithm-specific state initialization
m_mem = max(1, ctrl%lbfgs_m)
if (ctrl%ialgo == 1) then
    allocate(s_hist(3, natm, m_mem), y_hist(3, natm, m_mem), rho_hist(m_mem), alpha_q(m_mem), q_vec(3, natm))
    nhist = 0; head = 0
else if (ctrl%ialgo == 4) then
    allocate(vel(3, natm))
    vel = 0.0_wp
    dt_fire = 0.15_wp
    dt_max = 1.0_wp
    dt_min = 0.005_wp
    a_start = 0.10_wp
    a_fire = a_start
    f_inc = 1.1_wp
    f_dec = 0.5_wp
    f_alpha = 0.99_wp
    n_pos = 0
end if

alpha_prev = 1.0_wp
gamma_h0 = 1.0_wp
dg_prev = 0.0_wp
cg_rst = 0
n_fail_ls = 0
p_dir = -g_cur
de = 0.0_wp

! Main optimization loop
do icyc = 1, ctrl%max_cyc

    if (ctrl%ialgo == 4) then
        !================ FIRE (Fast Inertial Relaxation Engine) ================
        ! Semi-implicit Euler step with adaptive velocity mixing & step clamping
        p_fire = -sum(g_cur * vel) ! F . v where F = -g
        if (p_fire > 0.0_wp) then
            vnorm = sqrt(sum(vel * vel))
            fnorm = sqrt(sum(g_cur * g_cur))
            if (fnorm > 1.0D-16) then
                vel = (1.0_wp - a_fire) * vel - a_fire * (vnorm / fnorm) * g_cur
            end if
            n_pos = n_pos + 1
            if (n_pos > 5) then
                dt_fire = min(dt_fire * f_inc, dt_max)
                a_fire = a_fire * f_alpha
            end if
        else
            vel = 0.0_wp
            dt_fire = max(dt_fire * f_dec, dt_min)
            a_fire = a_start
            n_pos = 0
        end if

        vel = vel - dt_fire * g_cur
        dx = dt_fire * vel
        pmax = max_atom_norm(natm, dx)
        if (pmax > ctrl%max_step_bohr) then
            dx = dx * (ctrl%max_step_bohr / pmax)
            vel = dx / dt_fire
        end if
        x_new = xyz_bohr + dx
        call ff_eval_energy_grad(ff, x_new, is_frozen, e_new, g_new, ierr)
        nfeval = nfeval + 1
        if (ierr /= 0) exit

        ! Safety check: if FIRE overshoots into a huge energy spike, roll back and damp
        if (e_new > e_cur + 0.05_wp) then
            vel = 0.0_wp
            dt_fire = max(dt_fire * 0.5_wp, dt_min)
            a_fire = a_start
            n_pos = 0
            dx = 0.25_wp * dx
            x_new = xyz_bohr + dx
            call ff_eval_energy_grad(ff, x_new, is_frozen, e_new, g_new, ierr)
            nfeval = nfeval + 1
            if (ierr /= 0) exit
        end if
        de = e_new - e_cur
        xyz_bohr = x_new
        e_cur = e_new
        g_cur = g_new

    else
        !================ Line-Search Methods: L-BFGS, CG, SD ================
        if (ctrl%ialgo == 1) then
            ! L-BFGS two-loop recursion
            if (nhist == 0) then
                p_dir = -g_cur
                pmax = max_atom_norm(natm, p_dir)
                alpha0 = min(1.0_wp, (0.10_wp / b2a_ff) / max(1.0D-12, pmax))
            else
                q_vec = g_cur
                do j = 0, nhist - 1
                    k_slot = mod(head - 1 - j + m_mem, m_mem) + 1
                    alpha_q(k_slot) = rho_hist(k_slot) * sum(s_hist(:, :, k_slot) * q_vec)
                    q_vec = q_vec - alpha_q(k_slot) * y_hist(:, :, k_slot)
                end do
                ! Barzilai-Borwein initial Hessian scaling from most recent pair
                sy = sum(s_hist(:, :, head) * y_hist(:, :, head))
                yy = sum(y_hist(:, :, head) * y_hist(:, :, head))
                gamma_h0 = sy / max(1.0D-20, yy)
                gamma_h0 = max(1.0D-6, min(1.0D4, gamma_h0))
                p_dir = gamma_h0 * q_vec
                do j = nhist - 1, 0, -1
                    k_slot = mod(head - 1 - j + m_mem, m_mem) + 1
                    beta_pr = rho_hist(k_slot) * sum(y_hist(:, :, k_slot) * p_dir)
                    p_dir = p_dir + s_hist(:, :, k_slot) * (alpha_q(k_slot) - beta_pr)
                end do
                p_dir = -p_dir
                if (sum(g_cur * p_dir) >= 0.0_wp) then
                    nhist = 0
                    p_dir = -g_cur
                    pmax = max_atom_norm(natm, p_dir)
                    alpha0 = min(1.0_wp, (0.10_wp / b2a_ff) / max(1.0D-12, pmax))
                else
                    alpha0 = 1.0_wp
                end if
            end if

        else if (ctrl%ialgo == 2) then
            ! Polak-Ribiere+ Conjugate Gradient with BB/secant initial step estimate
            if (icyc == 1 .or. cg_rst >= max(30, min(3 * nfree, 150))) then
                p_dir = -g_cur
                cg_rst = 0
                if (icyc == 1) then
                    pmax = max_atom_norm(natm, p_dir)
                    alpha0 = min(1.0_wp, (0.10_wp / b2a_ff) / max(1.0D-12, pmax))
                else
                    alpha0 = max(1.0D-3, min(10.0_wp, gamma_h0))
                end if
            else
                dg = sum(g_cur * p_dir)
                if (dg >= 0.0_wp) then
                    p_dir = -g_cur
                    cg_rst = 0
                    dg = sum(g_cur * p_dir)
                end if
                if (dg_prev < -1.0D-20 .and. dg < -1.0D-20) then
                    alpha0 = max(1.0D-4, min(10.0_wp * alpha_prev, alpha_prev * (dg_prev / dg)))
                else
                    alpha0 = max(1.0D-3, min(10.0_wp, gamma_h0))
                end if
            end if

        else
            ! Steepest Descent with Barzilai-Borwein adaptive initial step
            p_dir = -g_cur
            if (icyc == 1) then
                pmax = max_atom_norm(natm, p_dir)
                alpha0 = min(1.0_wp, (0.10_wp / b2a_ff) / max(1.0D-12, pmax))
            else
                alpha0 = max(1.0D-4, min(20.0_wp, gamma_h0))
            end if
        end if

        dg = sum(g_cur * p_dir)
        call opt_line_search(ctrl, ff, natm, is_frozen, xyz_bohr, e_cur, g_cur, p_dir, alpha0, &
                             x_new, e_new, g_new, alpha_act, nfeval, ls_ok, ierr)
        if (ierr /= 0) exit

        ! If line search failed on L-BFGS or CG direction, fall back to fresh Steepest Descent
        if (.not. ls_ok .and. (ctrl%ialgo == 1 .or. ctrl%ialgo == 2)) then
            if (ctrl%ialgo == 1) nhist = 0
            cg_rst = 0
            p_dir = -g_cur
            pmax = max_atom_norm(natm, p_dir)
            alpha0 = min(1.0_wp, (0.05_wp / b2a_ff) / max(1.0D-12, pmax))
            dg = sum(g_cur * p_dir)
            call opt_line_search(ctrl, ff, natm, is_frozen, xyz_bohr, e_cur, g_cur, p_dir, alpha0, &
                                 x_new, e_new, g_new, alpha_act, nfeval, ls_ok, ierr)
            if (ierr /= 0) exit
        end if

        dx = x_new - xyz_bohr
        de = e_new - e_cur

        if (.not. ls_ok) then
            n_fail_ls = n_fail_ls + 1
            if (n_fail_ls >= 3) exit
            cycle
        else
            n_fail_ls = 0
        end if

        ! Update algorithm history & Barzilai-Borwein curvature estimate
        sy = sum(dx * (g_new - g_cur))
        yy = sum((g_new - g_cur) * (g_new - g_cur))
        if (sy > 1.0D-20 .and. yy > 1.0D-20) then
            gamma_h0 = max(1.0D-5, min(20.0_wp, sy / yy))
        else
            gamma_h0 = max(1.0D-4, min(1.0_wp, alpha_act))
        end if

        if (ctrl%ialgo == 1) then
            ss = sum(dx * dx)
            if (sy > 1.0D-12 * sqrt(max(1.0D-30, ss * yy))) then
                head = mod(head, m_mem) + 1
                if (nhist < m_mem) nhist = nhist + 1
                s_hist(:, :, head) = dx
                y_hist(:, :, head) = g_new - g_cur
                rho_hist(head) = 1.0_wp / sy
            end if
        else if (ctrl%ialgo == 2) then
            g2_old = sum(g_cur * g_cur)
            if (g2_old > 1.0D-30) then
                beta_pr = max(0.0_wp, sum(g_new * (g_new - g_cur)) / g2_old)
            else
                beta_pr = 0.0_wp
            end if
            p_dir = -g_new + beta_pr * p_dir
            cg_rst = cg_rst + 1
            dg_prev = dg
        end if

        alpha_prev = max(1.0D-6, alpha_act)
        xyz_bohr = x_new
        e_cur = e_new
        g_cur = g_new
    end if

    call compute_opt_metrics(natm, g_cur, dx, is_frozen, fmax, frms, dxmax)

    if (traj_open) then
        call write_traj_frame(iu_traj, natm, eleidx, xyz_bohr, icyc, e_cur, e_cur * au2kcal_ff)
    end if

    if (ctrl%verbose) then
        write(*,"(1x,i5,1x,f16.8,1x,es12.4,1x,es12.4,1x,es12.4,1x,es12.4)") icyc, e_cur, de, fmax, frms, dxmax
    end if

    ! Convergence check (all 3 criteria met, or ultra-small gradient shortcut)
    conv_now = (fmax <= ctrl%tol_fmax .and. frms <= ctrl%tol_frms .and. dxmax <= ctrl%tol_dxmax)
    if (.not. conv_now) then
        if (fmax <= 0.1_wp * ctrl%tol_fmax .and. frms <= 0.1_wp * ctrl%tol_frms) conv_now = .true.
    end if

    if (conv_now) then
        res%converged = .true.
        res%ncyc = icyc
        exit
    end if
    res%ncyc = icyc
end do

if (traj_open) close(iu_traj)

! Compute RMSD between initial and final coordinates (in Angstrom)
rmsd2 = 0.0_wp
do i = 1, natm
    rmsd2 = rmsd2 + sum((xyz_bohr(:, i) - x_init(:, i))**2)
end do
res%rmsd_ang = sqrt(rmsd2 / real(natm, wp)) * b2a_ff
res%nfeval = nfeval
res%ierr = ierr
res%e_final_au = e_cur
res%fmax_final = fmax
res%frms_final = frms
res%dxmax_final = dxmax
res%de_final = de

if (allocated(vel)) deallocate(vel)
if (allocated(s_hist)) deallocate(s_hist, y_hist, rho_hist, alpha_q, q_vec)
deallocate(x_init, g_cur, g_new, x_new, dx, p_dir)
end subroutine geomopt_driver


!!==============================================================================
!! General Harmonic Vibrational Frequency Analysis (0D & 3D / PBC Systems)
!!
!! Computes harmonic vibrational frequencies (cm^-1, negative = imaginary),
!! normalized Cartesian normal-mode displacements, reduced masses (amu), force
!! constants (mDyne/A), and zero-point vibrational energy (Hartree) from any
!! inputted Cartesian Hessian matrix (Hartree / Bohr^2).
!!
!! Projection modes (iproj):
!!   0 = No projection (all 3N modes; e.g. constrained/partial Hessian)
!!   1 = Project out 3 translational modes only (standard for 3D/PBC systems)
!!   2 = Project out translational + rotational modes (0D molecules;
!!       automatically detects linear [5 TR] vs nonlinear [6 TR] geometry)
!!==============================================================================

subroutine calc_harm_freq(natm, xyz_bohr, masses_amu, hess_au, iproj, &
                          nproj_out, is_linear, nmode_out, freq_cm, &
                          mode_cart, red_mass, frc_const, zpe_au, ierr)
implicit none
integer, intent(in) :: natm, iproj
real(wp), intent(in) :: xyz_bohr(3, natm), masses_amu(natm), hess_au(3*natm, 3*natm)
integer, intent(out) :: nproj_out, nmode_out, ierr
logical, intent(out) :: is_linear
real(wp), intent(out) :: freq_cm(3*natm), mode_cart(3, natm, 3*natm)
real(wp), intent(out) :: red_mass(3*natm), frc_const(3*natm), zpe_au

! sqrt(m_e / amu) * (Ha -> cm^-1) = 219474.6313632 / sqrt(1822.888486209)
real(wp), parameter :: freq_conv_cm = 5140.487143_wp
! 1 Hartree / Bohr^2 = 15.56893 mDyne / Angstrom
real(wp), parameter :: auB2_to_mDyneA = 15.56893_wp

integer :: ndof, i, j, k, a, b, n_tr, n_vib, info, lwork, lw1, lw2
real(wp) :: mtot, com(3), dx(3), r2, inert(3, 3), ievals(3), iwork(32), vnorm, proj
real(wp) :: wq(1), u_norm2, inv_sq_mi, lam, rotv(3)
real(wp), allocatable :: sq_m(:), inv_sq_m(:), F_mw(:,:), Q_tr(:,:), v_cand(:)
real(wp), allocatable :: Q_full(:,:), tau(:), work(:), F_int(:,:), tmp_m(:,:), L_mw(:,:), evals(:)

nproj_out = 0; is_linear = .false.; nmode_out = 0; ierr = 0
freq_cm = 0.0_wp; mode_cart = 0.0_wp; red_mass = 0.0_wp; frc_const = 0.0_wp; zpe_au = 0.0_wp

if (natm <= 0) then
    ierr = 1; return
end if
if (iproj < 0 .or. iproj > 2) then
    ierr = 99; return
end if
if (any(masses_amu <= 0.0_wp)) then
    ierr = 8; return
end if

ndof = 3 * natm
allocate(sq_m(natm), inv_sq_m(natm), F_mw(ndof, ndof))
do i = 1, natm
    sq_m(i) = sqrt(masses_amu(i))
    inv_sq_m(i) = 1.0_wp / sq_m(i)
end do

! Step 1: Symmetrize Hessian and mass-weight: F_mw(i,j) = H(i,j) / sqrt(m_i * m_j)
do j = 1, natm
    do i = 1, natm
        do b = 1, 3
            do a = 1, 3
                F_mw(3*(i-1)+a, 3*(j-1)+b) = 0.5_wp * (hess_au(3*(i-1)+a, 3*(j-1)+b) + &
                    hess_au(3*(j-1)+b, 3*(i-1)+a)) * inv_sq_m(i) * inv_sq_m(j)
            end do
        end do
    end do
end do

! Step 2: Build orthonormal translational & rotational basis Q_tr in mass-weighted coords
n_tr = 0
allocate(Q_tr(ndof, 6), v_cand(ndof))
Q_tr = 0.0_wp

if (iproj >= 1) then
    ! 3 mass-weighted translational modes
    mtot = sum(masses_amu)
    do a = 1, 3
        v_cand = 0.0_wp
        do i = 1, natm
            v_cand(3*(i-1)+a) = sq_m(i)
        end do
        v_cand = v_cand / sqrt(mtot)
        n_tr = n_tr + 1
        Q_tr(:, n_tr) = v_cand
    end do
end if

if (iproj == 2 .and. natm >= 2) then
    ! Center of mass and 3x3 inertia tensor (in amu * Bohr^2)
    mtot = sum(masses_amu)
    com = 0.0_wp
    do i = 1, natm
        com = com + masses_amu(i) * xyz_bohr(:, i)
    end do
    com = com / mtot

    inert = 0.0_wp
    do i = 1, natm
        dx = xyz_bohr(:, i) - com
        r2 = dx(1)*dx(1) + dx(2)*dx(2) + dx(3)*dx(3)
        do b = 1, 3
            do a = 1, 3
                inert(a, b) = inert(a, b) - masses_amu(i) * dx(a) * dx(b)
            end do
            inert(b, b) = inert(b, b) + masses_amu(i) * r2
        end do
    end do

    call dsyev('V', 'U', 3, inert, 3, ievals, iwork, 32, info)
    if (info /= 0) then
        ierr = 9
        deallocate(sq_m, inv_sq_m, F_mw, Q_tr, v_cand)
        return
    end if

    if (ievals(3) > 1.0D-10) then
        if (ievals(1) < max(1.0D-6 * ievals(3), 1.0D-8)) then
            is_linear = .true.
        end if
        do a = 1, 3
            if (is_linear .and. a == 1) cycle ! Skip zero-inertia molecular axis
            if (ievals(a) < 1.0D-10) cycle
            v_cand = 0.0_wp
            do i = 1, natm
                dx = xyz_bohr(:, i) - com
                ! Infinitesimal rotation around principal axis inert(:, a): e_a x dx
                rotv(1) = inert(2, a)*dx(3) - inert(3, a)*dx(2)
                rotv(2) = inert(3, a)*dx(1) - inert(1, a)*dx(3)
                rotv(3) = inert(1, a)*dx(2) - inert(2, a)*dx(1)
                v_cand(3*(i-1)+1:3*i) = sq_m(i) * rotv
            end do
            ! Double modified Gram-Schmidt against existing Q_tr columns
            do k = 1, 2
                do j = 1, n_tr
                    proj = dot_product(Q_tr(:, j), v_cand)
                    v_cand = v_cand - proj * Q_tr(:, j)
                end do
            end do
            vnorm = sqrt(dot_product(v_cand, v_cand))
            if (vnorm > 1.0D-8) then
                n_tr = n_tr + 1
                Q_tr(:, n_tr) = v_cand / vnorm
            end if
        end do
    end if
end if

nproj_out = n_tr
n_vib = ndof - n_tr
if (n_vib <= 0) then
    nmode_out = 0
    deallocate(sq_m, inv_sq_m, F_mw, Q_tr, v_cand)
    return
end if

! Step 3: Project into pure internal subspace (n_vib x n_vib) and diagonalize
allocate(F_int(n_vib, n_vib), evals(n_vib), L_mw(ndof, n_vib))

if (n_tr == 0) then
    F_int = F_mw
    call dsyev('V', 'U', n_vib, F_int, n_vib, evals, wq, -1, info)
    lwork = max(3*n_vib, nint(wq(1)))
    allocate(work(lwork))
    call dsyev('V', 'U', n_vib, F_int, n_vib, evals, work, lwork, info)
    deallocate(work)
    if (info /= 0) then
        ierr = 9
        deallocate(sq_m, inv_sq_m, F_mw, Q_tr, v_cand, F_int, evals, L_mw)
        return
    end if
    L_mw = F_int
else
    ! Build exact orthogonal complement Q_int (ndof x n_vib) via LAPACK QR of Q_tr
    allocate(Q_full(ndof, ndof), tau(n_tr), tmp_m(ndof, n_vib))
    Q_full = 0.0_wp
    Q_full(:, 1:n_tr) = Q_tr(:, 1:n_tr)

    call dgeqrf(ndof, n_tr, Q_full, ndof, tau, wq, -1, info)
    lw1 = nint(wq(1))
    call dorgqr(ndof, ndof, n_tr, Q_full, ndof, tau, wq, -1, info)
    lw2 = nint(wq(1))
    lwork = max(1, lw1, lw2)
    allocate(work(lwork))
    call dgeqrf(ndof, n_tr, Q_full, ndof, tau, work, lwork, info)
    if (info == 0) call dorgqr(ndof, ndof, n_tr, Q_full, ndof, tau, work, lwork, info)
    deallocate(work, tau)
    if (info /= 0) then
        ierr = 9
        deallocate(sq_m, inv_sq_m, F_mw, Q_tr, v_cand, F_int, evals, L_mw, Q_full, tmp_m)
        return
    end if

    ! F_int = Q_int^T * F_mw * Q_int, where Q_int = Q_full(:, n_tr+1:ndof)
    call dgemm('N', 'N', ndof, n_vib, ndof, 1.0_wp, F_mw, ndof, Q_full(1, n_tr+1), ndof, 0.0_wp, tmp_m, ndof)
    call dgemm('T', 'N', n_vib, n_vib, ndof, 1.0_wp, Q_full(1, n_tr+1), ndof, tmp_m, ndof, 0.0_wp, F_int, n_vib)
    do j = 1, n_vib
        do i = j + 1, n_vib
            lam = 0.5_wp * (F_int(i, j) + F_int(j, i))
            F_int(i, j) = lam; F_int(j, i) = lam
        end do
    end do

    call dsyev('V', 'U', n_vib, F_int, n_vib, evals, wq, -1, info)
    lwork = max(3*n_vib, nint(wq(1)))
    allocate(work(lwork))
    call dsyev('V', 'U', n_vib, F_int, n_vib, evals, work, lwork, info)
    deallocate(work)
    if (info /= 0) then
        ierr = 9
        deallocate(sq_m, inv_sq_m, F_mw, Q_tr, v_cand, F_int, evals, L_mw, Q_full, tmp_m)
        return
    end if

    ! Lift internal eigenvectors back to mass-weighted 3N coordinates: L_mw = Q_int * F_int
    call dgemm('N', 'N', ndof, n_vib, n_vib, 1.0_wp, Q_full(1, n_tr+1), ndof, F_int, n_vib, 0.0_wp, L_mw, ndof)
    deallocate(Q_full, tmp_m)
end if

! Step 4: Convert eigenvalues to cm^-1, un-mass-weight modes, compute reduced masses & ZPE
nmode_out = n_vib
zpe_au = 0.0_wp
do k = 1, n_vib
    lam = evals(k)
    if (lam >= 0.0_wp) then
        freq_cm(k) = freq_conv_cm * sqrt(lam)
        zpe_au = zpe_au + 0.5_wp * (freq_cm(k) / au2cm_ff)
    else
        freq_cm(k) = -freq_conv_cm * sqrt(-lam)
    end if

    u_norm2 = 0.0_wp
    do i = 1, natm
        inv_sq_mi = inv_sq_m(i)
        mode_cart(1:3, i, k) = L_mw(3*(i-1)+1:3*i, k) * inv_sq_mi
        u_norm2 = u_norm2 + dot_product(mode_cart(1:3, i, k), mode_cart(1:3, i, k))
    end do
    if (u_norm2 > 1.0D-30) then
        red_mass(k) = 1.0_wp / u_norm2
        mode_cart(:, :, k) = mode_cart(:, :, k) * sqrt(red_mass(k))
    else
        red_mass(k) = 0.0_wp
    end if
    frc_const(k) = lam * red_mass(k) * auB2_to_mDyneA
end do

deallocate(sq_m, inv_sq_m, F_mw, Q_tr, v_cand, F_int, evals, L_mw)
end subroutine calc_harm_freq


!!---- Write harmonic vibrational normal modes to standard Molden file
!!     ([FR-COORD] and [FR-NORM-COORD] are in Bohr per Molden specification)
subroutine write_vib_molden(fname, title, natm, eleidx, xyz_bohr, nmode, freq_cm, mode_cart_full, ierr)
implicit none
character(len=*), intent(in) :: fname, title
integer, intent(in) :: natm, eleidx(natm), nmode
real(wp), intent(in) :: xyz_bohr(3, natm), freq_cm(nmode), mode_cart_full(3, natm, nmode)
integer, intent(out) :: ierr
integer :: iu, i, k

open(newunit=iu, file=trim(fname), status="replace", action="write", iostat=ierr)
if (ierr /= 0) return

write(iu, "(a)") "[Molden Format]"
write(iu, "(a)") "[Title]"
write(iu, "(a)") " " // trim(title)
write(iu, "(a)") "[FREQ]"
do k = 1, nmode
    write(iu, "(f12.4)") freq_cm(k)
end do
write(iu, "(a)") "[FR-COORD]"
do i = 1, natm
    write(iu, "(1x,a2,3f14.6)") eleidx_to_sym(eleidx(i)), xyz_bohr(1, i), xyz_bohr(2, i), xyz_bohr(3, i)
end do
write(iu, "(a)") "[FR-NORM-COORD]"
do k = 1, nmode
    write(iu, "(' vibration',i6)") k
    do i = 1, natm
        write(iu, "(3f14.6)") mode_cart_full(1, i, k), mode_cart_full(2, i, k), mode_cart_full(3, i, k)
    end do
end do
close(iu)
end subroutine write_vib_molden

end module geomopt_mod


!!==============================================================================
!! Pure External Computational Entry Point (No defvar Dependency)
!!==============================================================================

subroutine geomopt_run_core(natm, eleidx, xyz_bohr, pbc_dim, cellv_bohr, &
                            use_conn_in, conn_dim, conn_in, is_frozen, &
                            imethod, ialgo, max_cyc, tol_fmax, tol_frms, tol_dxmax, &
                            chgnet_int, use_qeq, vdw_rcut_ang, save_traj, traj_file, &
                            verbose, nthr, converged, ncyc, nfeval, e_init_au, e_final_au, &
                            fmax_final, frms_final, rmsd_ang, ierr)
use geomopt_mod
implicit none
integer, intent(in) :: natm, eleidx(natm), pbc_dim, conn_dim
integer, intent(in) :: imethod, ialgo, max_cyc, chgnet_int, nthr
real(wp), intent(inout) :: xyz_bohr(3, natm)
real(wp), intent(in) :: cellv_bohr(3, 3), tol_fmax, tol_frms, tol_dxmax, vdw_rcut_ang
logical, intent(in) :: use_conn_in, is_frozen(natm), use_qeq, save_traj, verbose
integer(2), intent(in) :: conn_in(conn_dim, conn_dim)
character(len=*), intent(in) :: traj_file
logical, intent(out) :: converged
integer, intent(out) :: ncyc, nfeval, ierr
real(wp), intent(out) :: e_init_au, e_final_au, fmax_final, frms_final, rmsd_ang

type(ff_engine_t) :: ff
type(opt_ctrl_t) :: ctrl
type(opt_res_t) :: res

ctrl%imethod = imethod
ctrl%ialgo = ialgo
ctrl%max_cyc = max_cyc
ctrl%tol_fmax = tol_fmax
ctrl%tol_frms = tol_frms
ctrl%tol_dxmax = tol_dxmax
ctrl%chgnet_int = chgnet_int
ctrl%use_qeq = use_qeq
ctrl%vdw_rcut_ang = vdw_rcut_ang
ctrl%save_traj = save_traj
ctrl%traj_file = traj_file
ctrl%verbose = verbose

converged = .false.; ncyc = 0; nfeval = 0; ierr = 0
e_init_au = 0.0_wp; e_final_au = 0.0_wp; fmax_final = 0.0_wp; frms_final = 0.0_wp; rmsd_ang = 0.0_wp

call ff_setup(imethod, natm, eleidx, xyz_bohr, pbc_dim, cellv_bohr, &
              use_conn_in, conn_dim, conn_in, chgnet_int, &
              use_qeq, vdw_rcut_ang, nthr, ff, ierr)
if (ierr /= 0) return

call geomopt_driver(ctrl, ff, natm, eleidx, is_frozen, xyz_bohr, res)
converged = res%converged
ncyc = res%ncyc
nfeval = res%nfeval
e_init_au = res%e_init_au
e_final_au = res%e_final_au
fmax_final = res%fmax_final
frms_final = res%frms_final
rmsd_ang = res%rmsd_ang
ierr = res%ierr

call ff_free(ff)
end subroutine geomopt_run_core


!!==============================================================================
!! Interactive Multiwfn UI (Main Function 300 -> Subfunction 10)
!!==============================================================================

subroutine geomopt_main
use defvar
use GUI
use util
use geomopt_mod
implicit none

type(opt_ctrl_t) :: ctrl
type(ff_engine_t) :: ff
type(opt_res_t) :: res
integer, allocatable :: eleidx(:), frz_list(:), free_map(:)
logical, allocatable :: is_frozen(:)
real(wp), allocatable :: xyz_bohr(:,:), xyz_sub(:,:), mass_sub(:), hess_sub(:,:)
real(wp), allocatable :: freq_cm(:), mode_cart(:,:,:), mode_full(:,:,:), red_mass(:), frc_const(:)
real(wp) :: cellv(3, 3), tmpchg, zpe_au, amp_ang, dmax_m, scl_m
integer(2) :: dummy_conn(1, 1)
integer :: isel, isel2, i, k, ia, nfrz, nfree, ndof_sub, conn_dim, ierr, itime1, itime2
integer :: iproj, nproj, nmode, nimag_sig, nimag_any, k1, k2
logical :: use_conn_in, has_mol_conn, used_fd, is_lin, ok_setup
character(len=2000) :: c2000tmp
character(len=200) :: c200tmp
character(len=16) :: method_str, algo_str, conv_str
character(len=2), allocatable :: gaff_atypes(:)

if (ncenter <= 0) then
    write(*,*) "Error: No atomic coordinates are currently loaded!"
    return
end if

if (allocated(b) .or. allocated(CObasa)) then
    write(*,"(/,a)") " WARNING: Wavefunction information is currently loaded in memory."
    write(*,"(a)") " Once geometry optimization is performed, all wavefunction information will be &
    &deallocated because it will no longer correspond to the updated geometry!"
end if

has_mol_conn = .false.
if (ifPBC == 0 .and. allocated(connmat) .and. (ifiletype == 11 .or. ifiletype == 13)) then
    if (size(connmat, 1) >= ncenter .and. size(connmat, 2) >= ncenter) then
        has_mol_conn = any(connmat(1:ncenter, 1:ncenter) > 0_2)
    end if
end if

if (ifPBC > 0) then !Periodic systems
    write(*,"(a,i1,a)") " Periodic (", ifPBC, "D PBC) system: connectivity (including cell-crossing bonds) and bond orders will be &
    &automatically perceived from 3D coordinates and cell vectors for all force fields"
else if (has_mol_conn) then !Isolated system, connectivity is available now
    write(*,*) "Note on how connectivity and bond orders are determined:"
    write(*,"(a)") "  - UFF / GAFF / GAFF2: connectivity is taken directly from the input .mol/.mol2 file"
    write(*,"(a)") "  - MMFF94 / MMFF94s: connectivity and bond orders are determined from 3D coordinates"
else !Isolated system, no connectivity available now
    write(*,"(a)") " Note: Connectivity and bond orders will be automatically determined from"
    write(*,"(a)") " atomic coordinates for all force fields"
end if

! Initialize defaults
ctrl = opt_ctrl_t()
dummy_conn = 0_2

! Determine default net charge from loaded file
if (loadcharge /= -99) then
    ctrl%chgnet_int = loadcharge
else if (nelec > 0.0_wp) then
    tmpchg = sum(a(:)%charge) - nelec
    ctrl%chgnet_int = nint(tmpchg)
else
    ctrl%chgnet_int = 0
end if

allocate(eleidx(ncenter), is_frozen(ncenter), xyz_bohr(3, ncenter))
is_frozen = .false.

optmenu: do while (.true.)
    if (size(is_frozen) /= ncenter) then
        deallocate(eleidx, is_frozen, xyz_bohr)
        allocate(eleidx(ncenter), is_frozen(ncenter), xyz_bohr(3, ncenter))
        is_frozen = .false.
    end if

    method_str = ff_method_name(ctrl%imethod)

    select case (ctrl%ialgo)
    case (1); algo_str = "L-BFGS"
    case (2); algo_str = "CG (PR+)"
    case (3); algo_str = "Steepest Descent"
    case (4); algo_str = "FIRE"
    case default; algo_str = "L-BFGS"
    end select

    select case (ctrl%iconv_preset)
    case (1); conv_str = "Loose"
    case (2); conv_str = "Normal"
    case (3); conv_str = "Tight"
    case default; conv_str = "Custom"
    end select

    nfrz = count(is_frozen)

    write(*,*)
    call menutitle("Geometry optimization and vibrational analysis", 14, 1)
    if (ifPBC > 0) then
        write(*,"(a,i1,a)") " Periodic boundary condition: ", ifPBC, &
              "D PBC enabled (cell vectors are kept fixed during optimization)"
    end if
    write(*,*) "-9 Restore the original geometry"
    if (ifPBC == 3) write(*,*) "-4 Output system to .cif file"
    write(*,*) "-2 Output system to .pdb file   -1 Output system to .xyz file"
    write(*,*) " 0 Return"
    write(*,*) " 1 Start geometry optimization"
    write(*,*) " 2 Calculate harmonic vibrational modes"
    write(*,*) " 3 Visualize current geometry"
    write(*,"(a)") "  4 Select method for energy and derivatives, current: " // trim(method_str)
    write(*,"(a)") "  5 Select optimization algorithm, current: " // trim(algo_str)
    write(*,"(a)") "  6 Set convergence criteria of geometry optimization, current: " // trim(conv_str)
    write(*,"(a,i6)") "  7 Set maximum number of optimization cycles, current:", ctrl%max_cyc
    if (nfrz == 0) then
        write(*,*) " 8 Set frozen atoms, current: None"
    else
        write(*,"(a,i6,a)") "  8 Set frozen atoms, current:", nfrz, " atom(s) frozen"
    end if
    if (ctrl%save_traj) then
        write(*,"(a)") "  9 Toggle saving optimization trajectory, current: Yes (" // trim(ctrl%traj_file) // ")"
    else
        write(*,*) " 9 Toggle saving optimization trajectory, current: No"
    end if
    if (ctrl%imethod == 1) then
        if (ctrl%use_qeq) then
            write(*,*) "10 Toggle QEq electrostatic interaction term for UFF, current: Yes"
        else
            write(*,*) "10 Toggle QEq electrostatic interaction term for UFF, current: No"
        end if
    else if (ctrl%imethod == 4) then
        if (ctrl%use_gaff_chg) then
            write(*,*) "10 Toggle AM1-BCC electrostatic interaction term for GAFF, current: Yes"
        else
            write(*,*) "10 Toggle AM1-BCC electrostatic interaction term for GAFF, current: No"
        end if
    else if (ctrl%imethod == 5) then
        if (ctrl%use_gaff_chg) then
            write(*,*) "10 Toggle ABCG2 electrostatic interaction term for GAFF2, current: Yes"
        else
            write(*,*) "10 Toggle ABCG2 electrostatic interaction term for GAFF2, current: No"
        end if
    end if
    write(*,"(a,i5)") " 11 Set net charge of system (for topology/charge perception), current:", ctrl%chgnet_int
    if (ifPBC > 0) then
        write(*,"(a,f6.2,a)") " 12 Set periodic vdW cutoff radius, current:", ctrl%vdw_rcut_ang, " Angstrom"
    end if
    if (ctrl%imethod == 4 .or. ctrl%imethod == 5) then
        write(*,"(a)") " 13 Print " // trim(method_str) // " atomic types of all atoms"
    end if

    read(*,*) isel

    if (isel == 0) then
        deallocate(eleidx, is_frozen, xyz_bohr)
        return
    else if (isel == -9) then
        if (allocated(a_org)) then
            deallocate(a)
            ncenter = ncenter_org
            allocate(a(ncenter))
            a = a_org
            ifPBC = ifPBC_org
            cellv1 = cellv1_org; cellv2 = cellv2_org; cellv3 = cellv3_org
            call init_PBC
            write(*,*) "Current geometry has been restored to the original one."
        else
            write(*,*) "Error: Original geometry backup is not available."
        end if
    else if (isel == -4) then
        if (ifPBC < 3) then
            write(*,*) "Error: .cif export is only supported for 3D periodic systems."
        else
            call outcif_wrapper
        end if
    else if (isel == -2) then
        call outpdb_wrapper
    else if (isel == -1) then
        call outxyz_wrapper
    else if (isel == 3) then
        if (ncenter <= 300) then
            write(*,*) "Atom list:"
            call showcoordA(0)
        end if
        call drawmolgui
    else if (isel == 4) then
        write(*,*)
        write(*,*) "Select method for evaluating energy and derivatives:"
        write(*,*) "1 Universal Force Field (UFF) [Default, Z = 1..103]"
        write(*,*) "2 MMFF94 (Merck Molecular Force Field 94, organic molecules & selected ions)"
        write(*,*) "3 MMFF94s (Static MMFF94 variant with planar conjugated nitrogens)"
        write(*,*) "4 GAFF (General AMBER Force Field, organic molecules)"
        write(*,*) "5 GAFF2 (General AMBER Force Field 2, organic molecules)"
        read(*,*) isel2
        if (isel2 >= 1 .and. isel2 <= 5) then
            ctrl%imethod = isel2
        else
            write(*,*) "Invalid selection, keeping current method."
        end if
    else if (isel == 5) then
        write(*,*)
        write(*,*) "Select optimization algorithm:"
        write(*,*) "1 L-BFGS (Fastest general choice for small to large systems) [Default]"
        write(*,*) "2 Conjugate Gradient (Polak-Ribiere+ with automatic restart)"
        write(*,*) "3 Steepest Descent (Adaptive backtracking, safe for very poor structures)"
        write(*,*) "4 FIRE (Fast Inertial Relaxation Engine, robust for distorted/large systems)"
        read(*,*) isel2
        if (isel2 >= 1 .and. isel2 <= 4) then
            ctrl%ialgo = isel2
        else
            write(*,*) "Invalid selection, keeping current algorithm."
        end if
    else if (isel == 6) then
        write(*,*)
        write(*,"(a,es8.1,a,es8.1,a,es8.1)") " Current thresholds (a.u.): Fmax=", ctrl%tol_fmax, &
              ", Frms=", ctrl%tol_frms, ", dXmax=", ctrl%tol_dxmax
        write(*,*) "Select convergence criteria preset (all in a.u.):"
        write(*,*) "1 Loose  (Fmax=2.5E-3, Frms=1.7E-3, dXmax=1.0E-2)"
        write(*,*) "2 Normal (Fmax=4.5E-4, Frms=3.0E-4, dXmax=1.8E-3) [Default]"
        write(*,*) "3 Tight  (Fmax=1.5E-5, Frms=1.0E-5, dXmax=6.0E-5)"
        write(*,*) "4 Custom"
        read(*,*) isel2
        if (isel2 == 1) then
            ctrl%iconv_preset = 1
            ctrl%tol_fmax = 2.5D-3; ctrl%tol_frms = 1.7D-3; ctrl%tol_dxmax = 1.0D-2
        else if (isel2 == 2) then
            ctrl%iconv_preset = 2
            ctrl%tol_fmax = 4.5D-4; ctrl%tol_frms = 3.0D-4; ctrl%tol_dxmax = 1.8D-3
        else if (isel2 == 3) then
            ctrl%iconv_preset = 3
            ctrl%tol_fmax = 1.5D-5; ctrl%tol_frms = 1.0D-5; ctrl%tol_dxmax = 6.0D-5
        else if (isel2 == 4) then
            ctrl%iconv_preset = 4
            write(*,*) "Input Max force threshold in Hartree/Bohr (e.g. 4.5E-4):"
            read(*,*) ctrl%tol_fmax
            write(*,*) "Input RMS force threshold in Hartree/Bohr (e.g. 3.0E-4):"
            read(*,*) ctrl%tol_frms
            write(*,*) "Input Max displacement threshold in Bohr (e.g. 1.8E-3):"
            read(*,*) ctrl%tol_dxmax
        end if
    else if (isel == 7) then
        write(*,*) "Input maximum number of optimization cycles (e.g. 1000):"
        read(*,*) isel2
        if (isel2 > 0) ctrl%max_cyc = isel2
    else if (isel == 8) then
        write(*,"(a)") " Input indices of atoms to freeze, e.g. 1,3-6,8"
        write(*,"(a)") " Input ""none"" (or press ENTER directly) to unfreeze all atoms"
        read(*,"(a)") c2000tmp
        c2000tmp = adjustl(c2000tmp)
        if (len_trim(c2000tmp) == 0 .or. trim(c2000tmp) == "none" .or. trim(c2000tmp) == "NONE") then
            is_frozen = .false.
            write(*,*) "All atoms have been unfrozen."
        else
            call str2arr(c2000tmp, nfrz)
            if (nfrz > 0) then
                allocate(frz_list(nfrz))
                call str2arr(c2000tmp, nfrz, frz_list)
                if (any(frz_list < 1 .or. frz_list > ncenter)) then
                    write(*,*) "Error: Some atom indices are out of range! Frozen list unchanged."
                else
                    is_frozen = .false.
                    do i = 1, nfrz
                        is_frozen(frz_list(i)) = .true.
                    end do
                    write(*,"(i6,a)") count(is_frozen), " atom(s) have been frozen."
                end if
                deallocate(frz_list)
            end if
        end if
    else if (isel == 9) then
        ctrl%save_traj = .not. ctrl%save_traj
        if (ctrl%save_traj) then
            write(*,*) "Input filename for trajectory (press ENTER to use opt_traj.xyz):"
            read(*,"(a)") c200tmp
            if (len_trim(c200tmp) > 0) then
                ctrl%traj_file = trim(adjustl(c200tmp))
            else
                ctrl%traj_file = "opt_traj.xyz"
            end if
        end if
    else if (isel == 10 .and. ctrl%imethod == 1) then
        ctrl%use_qeq = .not. ctrl%use_qeq
        if (ctrl%use_qeq) then
            write(*,"(a)") " Note: QEq charges will be computed once at the initial geometry and kept fixed during optimization."
        end if
    else if (isel == 10 .and. (ctrl%imethod == 4 .or. ctrl%imethod == 5)) then
        ctrl%use_gaff_chg = .not. ctrl%use_gaff_chg
        if (ctrl%use_gaff_chg) then
            write(*,"(a)") " Note: " // trim(merge("AM1-BCC", "ABCG2  ", ctrl%imethod == 4)) // &
                  " charges will be computed once at the initial geometry and kept fixed during optimization."
        end if
    else if (isel == 11) then
        write(*,*) "Input integer net charge of the system (e.g. 0, -1, 1):"
        read(*,*) ctrl%chgnet_int
    else if (isel == 12 .and. ifPBC > 0) then
        write(*,*) "Input periodic vdW cutoff radius in Angstrom (e.g. 9.0, minimum 6.0):"
        read(*,*) ctrl%vdw_rcut_ang
        ctrl%vdw_rcut_ang = max(6.0_wp, ctrl%vdw_rcut_ang)
    else if (isel == 13 .and. (ctrl%imethod == 4 .or. ctrl%imethod == 5)) then
        allocate(gaff_atypes(ncenter))
        call get_gaff_atom_types(ctrl%imethod - 3, 1, ncenter, ctrl%chgnet_int, gaff_atypes, ierr)
        if (ierr /= 0) then
            write(*,"(a,i4)") " Error: Failed to determine " // trim(method_str) // " atomic types, error code:", ierr
        else
            write(*,"(/,a)") " " // trim(method_str) // " atomic types:"
            do i = 1, ncenter
                write(*,"(2x,i5,'(',a2,'): ',a2)", advance="no") i, eleidx_to_sym(a(i)%index), gaff_atypes(i)
                if (mod(i, 5) == 0 .or. i == ncenter) write(*,*)
            end do
        end if
        deallocate(gaff_atypes)
    else if (isel == 1) then
        !================ Run Geometry Optimization ================
        call walltime(itime1)
        call setup_ff_from_mem(ff, ok_setup)
        if (.not. ok_setup) cycle optmenu

        call ff_print_setup_info(ff)

        write(*,"(a,i6,a,i6,a)") " Starting " // trim(algo_str) // " optimization (", &
              count(.not. is_frozen), " free /", count(is_frozen), " frozen atoms)..."

        call geomopt_driver(ctrl, ff, ncenter, eleidx, is_frozen, xyz_bohr, res)
        call walltime(itime2)

        if (res%ierr == 7) then
            write(*,*) "Error: All atoms are frozen; nothing to optimize!"
            call ff_free(ff)
            cycle optmenu
        else if (res%ierr /= 0) then
            write(*,"(a,i4)") " Error during optimization, error code:", res%ierr
            call ff_free(ff)
            cycle optmenu
        end if

        write(*,*)
        if (res%converged) then
            write(*,"(a,i6,a,i7,a)") " Optimization converged successfully after ", res%ncyc, &
                  " cycles (", res%nfeval, " energy/force evaluations)!"
        else
            write(*,"(a,i6,a,i7,a)") " WARNING: Optimization did NOT fully converge within ", res%ncyc, &
                  " cycles (", res%nfeval, " evaluations)."
        end if
        write(*,"(a,i8,a)") " Wall time:", itime2 - itime1, " s"
        write(*,"(a,f16.8,a,f13.5,a)") " Initial energy: ", res%e_init_au, " a.u. (", &
              res%e_init_au * au2kcal_ff, " kcal/mol)"
        write(*,"(a,f16.8,a,f13.5,a)") " Final energy:   ", res%e_final_au, " a.u. (", &
              res%e_final_au * au2kcal_ff, " kcal/mol)"
        write(*,"(a,f16.8,a,f13.5,a)") " Energy change:  ", res%e_final_au - res%e_init_au, " a.u. (", &
              (res%e_final_au - res%e_init_au) * au2kcal_ff, " kcal/mol)"
        write(*,"(a,2es13.4,a)") " Final Fmax / Frms:", res%fmax_final, res%frms_final, " Ha/Bohr"
        write(*,"(a,f10.5,a)") " Coordinate RMSD vs initial geometry:", res%rmsd_ang, " Angstrom"
        call ff_print_energy_breakdown(ff)

        if (ctrl%save_traj) then
            write(*,"(a)") " Optimization trajectory has been saved to " // trim(ctrl%traj_file)
        end if

        do i = 1, ncenter
            a(i)%x = xyz_bohr(1, i)
            a(i)%y = xyz_bohr(2, i)
            a(i)%z = xyz_bohr(3, i)
        end do
        call deallo_wfn_if_loaded()
        write(*,"(a)") " Optimized coordinates have been updated in memory (can directly proceed to &
        &charge calculations, visualization, or file export)."

        call ff_free(ff)
    else if (isel == 2) then
        !================ Harmonic Vibrational Frequency Analysis ================
        nfree = count(.not. is_frozen)
        if (nfree <= 0) then
            write(*,*) "Error: All atoms are frozen; cannot compute vibrational frequencies!"
            cycle optmenu
        end if

        call walltime(itime1)
        call setup_ff_from_mem(ff, ok_setup)
        if (.not. ok_setup) cycle optmenu

        ndof_sub = 3 * nfree
        allocate(free_map(nfree), xyz_sub(3, nfree), mass_sub(nfree), hess_sub(ndof_sub, ndof_sub))
        allocate(freq_cm(ndof_sub), mode_cart(3, nfree, ndof_sub), red_mass(ndof_sub), frc_const(ndof_sub))

        ia = 0
        do i = 1, ncenter
            if (.not. is_frozen(i)) then
                ia = ia + 1
                free_map(ia) = i
                xyz_sub(:, ia) = xyz_bohr(:, i)
                if (eleidx(i) >= 1 .and. eleidx(i) <= ubound(atmwei, 1)) then
                    mass_sub(ia) = atmwei(eleidx(i))
                else
                    mass_sub(ia) = 0.0_wp
                end if
            end if
        end do
        if (any(mass_sub <= 0.0_wp)) then
            write(*,*) "Error: Invalid atomic mass encountered (ghost or unsupported element)!"
            call ff_free(ff)
            deallocate(free_map, xyz_sub, mass_sub, hess_sub, freq_cm, mode_cart, red_mass, frc_const)
            cycle optmenu
        end if

        if (ifPBC == 0) then
            write(*,"(a)") " Computing analytical " // trim(method_str) // " Cartesian Hessian..."
        else
            write(*,"(a,i6,a)") " Computing ", ifPBC, "D PBC Hessian via central finite differences of analytical gradients..."
        end if
        call ff_eval_sub_hessian(ff, xyz_bohr, is_frozen, hess_sub, used_fd, ierr)
        call ff_free(ff)
        if (ierr /= 0) then
            write(*,"(a,i4)") " Error during Hessian evaluation, error code:", ierr
            deallocate(free_map, xyz_sub, mass_sub, hess_sub, freq_cm, mode_cart, red_mass, frc_const)
            cycle optmenu
        end if

        ! Select projection mode automatically: 0D free -> T+R, PBC free -> T only, frozen -> none
        if (nfrz > 0) then
            iproj = 0
        else if (ifPBC == 0) then
            iproj = 2
        else
            iproj = 1
        end if

        call calc_harm_freq(nfree, xyz_sub, mass_sub, hess_sub, iproj, &
                            nproj, is_lin, nmode, freq_cm, mode_cart, red_mass, frc_const, zpe_au, ierr)
        call walltime(itime2)

        if (ierr /= 0) then
            write(*,"(a,i4)") " Error during Hessian diagonalization, error code:", ierr
            deallocate(free_map, xyz_sub, mass_sub, hess_sub, freq_cm, mode_cart, red_mass, frc_const)
            cycle optmenu
        end if

        write(*,*)
        write(*,"(a,a,a,i6,a)") " Method: ", trim(method_str), "    Wall time:", itime2 - itime1, " s"
        if (used_fd) then
            write(*,"(a)") " Hessian: Central finite difference of analytical gradients"
        else
            write(*,"(a)") " Hessian: Exact analytical Cartesian second derivatives"
        end if
        if (nfrz > 0) then
            write(*,"(a,i6,a,i6,a)") " Mode space: Partial Hessian on", nfree, " free atoms (", &
                  nfrz, " frozen; T/R projection disabled)"
        else if (ifPBC > 0) then
            write(*,"(a,i1,a,i2,a,i6,a)") " Mode space: ", ifPBC, "D PBC (projected out ", nproj, &
                  " translational modes ->", nmode, " vibrational modes)"
        else if (is_lin) then
            write(*,"(a,i2,a,i6,a)") " Mode space: 0D linear molecule (projected out ", nproj, &
                  " T/R modes ->", nmode, " vibrational modes)"
        else
            write(*,"(a,i2,a,i6,a)") " Mode space: 0D nonlinear molecule (projected out ", nproj, &
                  " T/R modes ->", nmode, " vibrational modes)"
        end if

        if (nmode == 0) then
            write(*,*) "Note: No internal vibrational modes exist for this system."
            deallocate(free_map, xyz_sub, mass_sub, hess_sub, freq_cm, mode_cart, red_mass, frc_const)
            cycle optmenu
        end if

        write(*,"(/,a)") " Harmonic vibrational frequencies (cm^-1, negative = imaginary):"
        do k1 = 1, nmode, 5
            k2 = min(nmode, k1 + 4)
            write(*,"(5(1x,i4,':',f9.2))") (k, freq_cm(k), k = k1, k2)
        end do

        nimag_sig = count(freq_cm(1:nmode) < -10.0_wp)
        nimag_any = count(freq_cm(1:nmode) < 0.0_wp)
        write(*,*)
        if (nimag_sig > 0) then
            write(*,"(a,i5,a)") " WARNING: Found", nimag_sig, &
                  " imaginary vibrational frequency(ies) (< -10 cm^-1)!"
            write(*,"(a,f10.2,a)") " Lowest mode:", freq_cm(1), &
                  " cm^-1. Geometry is NOT a true local minimum (likely a saddle point or unconverged)"
        else if (nimag_any > 0) then
            write(*,"(a,i5,a,f8.2,a)") " Note: Found", nimag_any, &
                  " tiny negative mode(s) between -10 and 0 cm^-1 (lowest:", freq_cm(1), " cm^-1; likely numerical noise)."
        else
            write(*,"(a)") " No imaginary frequencies found! The geometry corresponds to a minimum"
        end if
        write(*,"(a,f10.2,a,f10.2,a)") " Lowest / Highest frequency:", freq_cm(1), " /", freq_cm(nmode), " cm^-1"
        write(*,"(a,f12.6,a,f10.4,a)") " Zero-point vibrational energy (ZPE):", zpe_au, " a.u. (", &
              zpe_au * au2kcal_ff, " kcal/mol)"

        ! Post-frequency actions submenu (Molden export & escape saddle point)
        freqmenu: do while (.true.)
            write(*,*)
            write(*,*) "0 Return to geometry optimization menu"
            write(*,*) "1 Export normal modes to Molden file (for visualizing vibrations)"
            if (freq_cm(1) < 0.0_wp) then
                write(*,"(a,f9.2,a)") " 2 Displace geometry along largest imaginary mode (", &
                      freq_cm(1), " cm^-1) to escape saddle point"
            end if
            read(*,*) isel2
            if (isel2 == 0) then
                exit freqmenu
            else if (isel2 == 1) then
                write(*,*) "Input Molden filename (press ENTER button to use opt_vib.molden):"
                read(*,"(a)") c200tmp
                if (len_trim(c200tmp) > 0) then
                    c200tmp = adjustl(c200tmp)
                else
                    c200tmp = "opt_vib.molden"
                end if
                allocate(mode_full(3, ncenter, nmode))
                mode_full = 0.0_wp
                do k = 1, nmode
                    do ia = 1, nfree
                        mode_full(:, free_map(ia), k) = mode_cart(:, ia, k)
                    end do
                end do
                call write_vib_molden(trim(c200tmp), "Harmonic vibrations from Multiwfn (" // &
                                      trim(method_str) // ")", ncenter, eleidx, xyz_bohr, &
                                      nmode, freq_cm(1:nmode), mode_full, ierr)
                deallocate(mode_full)
                if (ierr == 0) then
                    write(*,"(a)") " Normal modes have been exported to " // trim(c200tmp)
                else
                    write(*,*) "Error: Failed to write Molden file!"
                end if
            else if (isel2 == 2 .and. freq_cm(1) < 0.0_wp) then
                write(*,"(a)") " Input max atomic displacement in Angstrom"
                write(*,*) "e.g. 0.05 or -0.05; press ENTER button for 0.05"
                read(*,"(a)") c200tmp
                c200tmp = adjustl(c200tmp)
                if (len_trim(c200tmp) == 0) then
                    amp_ang = 0.05_wp
                else
                    read(c200tmp, *, iostat=ierr) amp_ang
                    if (ierr /= 0) then
                        write(*,*) "Invalid number, using default 0.05 Angstrom"
                        amp_ang = 0.05_wp
                    end if
                end if
                dmax_m = 0.0_wp
                do ia = 1, nfree
                    dmax_m = max(dmax_m, sqrt(sum(mode_cart(:, ia, 1)**2)))
                end do
                if (dmax_m > 1.0D-12) then
                    scl_m = (amp_ang / b2a_ff) / dmax_m
                    do ia = 1, nfree
                        i = free_map(ia)
                        a(i)%x = a(i)%x + scl_m * mode_cart(1, ia, 1)
                        a(i)%y = a(i)%y + scl_m * mode_cart(2, ia, 1)
                        a(i)%z = a(i)%z + scl_m * mode_cart(3, ia, 1)
                    end do
                    call deallo_wfn_if_loaded()
                    write(*,"(a,f8.4,a)") " Geometry displaced along mode 1 (max shift =", amp_ang, &
                          " Angstrom). Select option 1 to re-optimize"
                    exit freqmenu
                else
                    write(*,*) "Error: Mode 1 eigenvector norm is zero; geometry unchanged"
                end if
            end if
        end do freqmenu

        deallocate(free_map, xyz_sub, mass_sub, hess_sub, freq_cm, mode_cart, red_mass, frc_const)
    end if
end do optmenu

contains

    subroutine setup_ff_from_mem(ff_out, ok)
    type(ff_engine_t), intent(out) :: ff_out
    logical, intent(out) :: ok
    integer :: ii
    ok = .false.
    do ii = 1, ncenter
        eleidx(ii) = a(ii)%index
        xyz_bohr(1, ii) = a(ii)%x
        xyz_bohr(2, ii) = a(ii)%y
        xyz_bohr(3, ii) = a(ii)%z
    end do
    cellv(:, 1) = cellv1(:)
    cellv(:, 2) = cellv2(:)
    cellv(:, 3) = cellv3(:)
    use_conn_in = (ifPBC == 0 .and. allocated(connmat) .and. (ifiletype == 11 .or. ifiletype == 13))
    write(*,*)
    write(*,"(a)") " Setting up " // trim(method_str) // " topology and parameters..."
    if (use_conn_in) then
        conn_dim = ncenter
        call ff_setup(ctrl%imethod, ncenter, eleidx, xyz_bohr, ifPBC, cellv, &
                      .true., conn_dim, connmat, ctrl%chgnet_int, &
                      merge(ctrl%use_qeq, ctrl%use_gaff_chg, ctrl%imethod == 1), &
                      ctrl%vdw_rcut_ang, nthreads, ff_out, ierr)
    else
        conn_dim = 1
        call ff_setup(ctrl%imethod, ncenter, eleidx, xyz_bohr, ifPBC, cellv, &
                      .false., conn_dim, dummy_conn, ctrl%chgnet_int, &
                      merge(ctrl%use_qeq, ctrl%use_gaff_chg, ctrl%imethod == 1), &
                      ctrl%vdw_rcut_ang, nthreads, ff_out, ierr)
    end if
    if (ierr == 1) then
        if (ctrl%imethod == 1) then
            write(*,*) "Error: System contains unsupported element (UFF supports Z = 1..103, no ghost atoms)!"
        else
            write(*,"(a)") " Error: System contains atoms or bonding environments unsupported by " // &
                  trim(method_str) // "; consider using UFF instead"
        end if
    else if (ierr == 2) then
        write(*,*) "Error: Overlapping atoms detected (interatomic distance < 0.25 Angstrom)!"
    else if (ierr == 3) then
        write(*,*) "Error: Perceived number of bonds exceeded internal buffer!"
    else if (ierr == 5) then
        write(*,*) "Error: Invalid or degenerate periodic cell vectors!"
    else if (ierr == 6) then
        write(*,*) "Error: Fixed QEq charge calculation failed! Try disabling QEq or checking input geometry"
    else if (ierr == 10) then
        if (ctrl%imethod == 5) then
            write(*,"(a)") " Error: Cannot find data/gaff2.dat in current folder or in $Multiwfnpath/data/!"
        else
            write(*,"(a)") " Error: Cannot find data/gaff.dat in current folder or in $Multiwfnpath/data/!"
        end if
    else if (ierr == 11) then
        write(*,"(a)") " Error: Failed to parse GAFF/GAFF2 parameter .dat file!"
    else if (ierr == 12) then
        if (ifPBC > 0) then
            write(*,"(a)") " Error: AM1-BCC/ABCG2 charge calculation failed! Note that infinite covalent periodic"
            write(*,"(a)") "        frameworks cannot use AM1-BCC/ABCG2 (discrete PBC molecular crystals are supported,"
            write(*,"(a)") "        or disable AM1-BCC/ABCG2 electrostatic term via option 10)"
        else
            write(*,"(a)") " Error: AM1-BCC/ABCG2 charge calculation failed! Check net charge/geometry or disable via option 10"
        end if
    else if (ierr /= 0) then
        write(*,"(a,i4)") " Error during force-field setup, error code:", ierr
    else
        ok = .true.
    end if
    end subroutine setup_ff_from_mem

    subroutine deallo_wfn_if_loaded()
    if (allocated(b) .or. allocated(CObasa)) then
        if (loadcharge == -99 .and. nelec > 0.0_wp) then
            loadcharge = nint(sum(a(:)%charge) - nelec)
        end if
        call dealloall(2)
        write(*,"(a)") " Note: All wavefunction information has been deallocated because the geometry has changed"
    end if
    end subroutine deallo_wfn_if_loaded

end subroutine geomopt_main
