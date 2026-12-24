!===============================================================================
! Module: symmetry
!
! Self-contained Fortran 2008 molecular point-group symmetry module for
! Multiwfn. Provides point-group detection, symmetry-equivalent atom
! classification, exact symmetry operations, conjugacy classes, Mulliken
! standard orientation, analytical character tables, coordinate symmetrization,
! and Abelian subgroup extraction.
!
! Key capabilities:
!   - Point-group detection for all 3D molecular point groups:
!       * Atomic:        Kh
!       * Linear:        Cinfv, Dinfh
!       * Low-symmetry:  C1, Cs, Ci
!       * Axial (any n): Cn, Cnv, Cnh, Dn, Dnh, Dnd, S2n
!       * Polyhedral:    T, Th, Td, O, Oh, I, Ih
!   - Algebraically closed exact O(3) operation matrices, bijective atom
!     permutations, conjugacy classes, and Mulliken standard orientation frame.
!   - Exact analytical double-precision real character tables for all finite
!     point groups (arbitrary n), supporting orbital irreducible representation
!     projection.
!   - Transitive symmetry-equivalent atom classes (orbits) in canonical order.
!   - Coordinate symmetrization and largest Abelian subgroup extraction.
!   - Unit-agnostic (coord and tol simply use the same length unit),
!     non-mutating on input coordinates, thread-safe (no global state), and
!     supports arbitrary integer element indices (including Bq=0, lanthanides,
!     actinides, and Z > 118) with no hardcoded atom or operation limits.
!
! External subroutines (callable directly without "use symmetry"):
!   - sym_get_pg               : Lightweight helper returning only point-group label
!   - sym_get_pg_and_eqvatm    : Determine point group and equivalent atom classes
!   - det_orb_irrep            : Basis/coefficient-space orbital irrep determination (Function 6, option 39)
!
! Module public derived types (available via "use symmetry"):
!   - symop_t    : Single verified symmetry operation (R, kind, axis, class, perm)
!   - symclass_t : Conjugacy class of operations (label, size, member indices)
!   - chartab_t  : Exact analytical real character table for the point group
!   - sym_info_t : Complete symmetry analysis result object
!
! Module public routines (available via "use symmetry"):
!   - sym_analyze              : Full point-group, class, chartab & orbit analysis
!   - sym_symmetrize_coords    : Project noisy coordinates onto exact group symmetry
!   - sym_get_abelian_subgroup : Extract largest Abelian subgroup (D2h/C2v/C2h/...)
!   - sym_print_summary        : Print formatted symmetry report to any unit
!   - sym_free                 : Deallocate all dynamic memory in sym_info_t
!   - sym_rotmat_axis          : Construct exact 3x3 proper rotation matrix
!   - sym_reflmat_normal       : Construct exact 3x3 reflection matrix
!   - sym_improtmat_axis       : Construct exact 3x3 improper rotation matrix
!===============================================================================
module symmetry
  implicit none
  private

  integer, parameter, public :: sym_wp = kind(1.0d0)
  real(sym_wp), parameter :: PI = 3.1415926535897932384626433832795d0
  real(sym_wp), parameter :: TWOPI = 2.0d0 * PI
  real(sym_wp), parameter :: PHI = 0.5d0 * (1.0d0 + sqrt(5.0d0))

  ! Operation kind codes for symop_t%op_kind
  integer, parameter, public :: SYM_OP_E     = 0  ! Identity
  integer, parameter, public :: SYM_OP_I     = 1  ! Inversion
  integer, parameter, public :: SYM_OP_SIGMA = 2  ! Reflection plane
  integer, parameter, public :: SYM_OP_CN    = 3  ! Proper rotation C_n^k
  integer, parameter, public :: SYM_OP_SN    = 4  ! Improper rotation S_n^k

  ! Point-group family codes for sym_info_t%pg_family
  integer, parameter, public :: PG_FAM_C1    = 1
  integer, parameter, public :: PG_FAM_CS    = 2
  integer, parameter, public :: PG_FAM_CI    = 3
  integer, parameter, public :: PG_FAM_CN    = 4
  integer, parameter, public :: PG_FAM_S2N   = 5
  integer, parameter, public :: PG_FAM_CNH   = 6
  integer, parameter, public :: PG_FAM_CNV   = 7
  integer, parameter, public :: PG_FAM_DN    = 8
  integer, parameter, public :: PG_FAM_DNH   = 9
  integer, parameter, public :: PG_FAM_DND   = 10
  integer, parameter, public :: PG_FAM_T     = 11
  integer, parameter, public :: PG_FAM_TH    = 12
  integer, parameter, public :: PG_FAM_TD    = 13
  integer, parameter, public :: PG_FAM_O     = 14
  integer, parameter, public :: PG_FAM_OH    = 15
  integer, parameter, public :: PG_FAM_I     = 16
  integer, parameter, public :: PG_FAM_IH    = 17
  integer, parameter, public :: PG_FAM_CINFV = 18
  integer, parameter, public :: PG_FAM_DINFH = 19
  integer, parameter, public :: PG_FAM_KH    = 20

  !-----------------------------------------------------------------------------
  ! Derived type: symop_t
  ! Represents a single verified 3D point-group operation acting about origin.
  !-----------------------------------------------------------------------------
  type, public :: symop_t
    real(sym_wp) :: R(3,3) = 0.0d0      ! Exact orthogonal 3x3 matrix in input frame
    real(sym_wp) :: R_std(3,3) = 0.0d0  ! Exact orthogonal 3x3 matrix in standard frame
    integer      :: op_kind = SYM_OP_E  ! SYM_OP_E/I/SIGMA/CN/SN
    integer      :: order = 1           ! Rotation order n (1 for E/sigma, 2 for i)
    integer      :: power = 1           ! Exponent k in C_n^k or S_n^k
    real(sym_wp) :: axis(3) = 0.0d0     ! Unit axis or plane normal in input frame
    integer      :: class_id = 1        ! Index into sym_info_t%classes(:)
    real(sym_wp) :: max_err = 0.0d0     ! Max atomic displacement error for this op
    integer, allocatable :: perm(:)     ! Atom bijection: R * r_i ~= r_{perm(i)}
  end type symop_t

  !-----------------------------------------------------------------------------
  ! Derived type: symclass_t
  ! Represents a conjugacy class (real-merged for complex-conjugate cyclic pairs).
  !-----------------------------------------------------------------------------
  type, public :: symclass_t
    character(len=10) :: label = ' '    ! Canonical class label (e.g. '2C3', '3sv')
    integer           :: size = 0       ! Number of operations in this class (h_c)
    integer           :: rep_op = 0     ! Representative operation index in ops(:)
    integer, allocatable :: op_idx(:)   ! Indices of all member operations in ops(:)
  end type symclass_t

  !-----------------------------------------------------------------------------
  ! Derived type: chartab_t
  ! Exact analytical double-precision real character table aligned 1-to-1 with
  ! sym_info_t%classes(:). For complex-conjugate 1D pairs merged into a real 2D
  ! irrep (in Cn, Cnh, S2n, T, Th), is_complex_pair is .true. and proj_factor
  ! equals 1/|G| (whereas for true real irreps, proj_factor equals dim/|G|), so
  ! that P_Gamma = proj_factor * sum_g chi(Gamma, class(g)) * R_g always satisfies
  ! sum_Gamma P_Gamma = I to machine precision.
  !-----------------------------------------------------------------------------
  type, public :: chartab_t
    integer :: nclass = 0
    integer :: nirrep = 0
    character(len=6), allocatable :: irrep_label(:) ! Mulliken labels ('A1g','E2"',...)
    integer,          allocatable :: irrep_dim(:)   ! Physical real dimension (1..5)
    logical,          allocatable :: is_complex_pair(:)
    real(sym_wp),     allocatable :: proj_factor(:) ! Exact projector prefactor
    real(sym_wp),     allocatable :: chi(:,:)       ! (nirrep, nclass) exact characters
  end type chartab_t

  !-----------------------------------------------------------------------------
  ! Derived type: sym_info_t
  ! Complete result of molecular point-group analysis.
  !-----------------------------------------------------------------------------
  type, public :: sym_info_t
    character(len=5) :: pg_label = 'C1   ' ! Schoenflies label ('D6h','Dinfh','Kh',...)
    integer          :: pg_family = PG_FAM_C1
    integer          :: pg_n = 1           ! Principal axis order (0 for Kh/linear)
    integer          :: natoms = 0         ! Number of atoms analyzed
    integer          :: group_order = 1    ! Finite order |G|, or -1 for infinite
    logical          :: is_linear = .false.
    logical          :: is_atom = .false.
    logical          :: is_abelian = .true.
    logical          :: is_chiral = .true.
    logical          :: is_polar = .true.
    real(sym_wp)     :: tol_used = 0.0d0   ! Tolerance supplied to sym_analyze
    real(sym_wp)     :: max_sym_err = 0.0d0! Worst atomic error across all ops
    real(sym_wp)     :: origin(3) = 0.0d0  ! Geometric symmetry center in input frame
    real(sym_wp)     :: axes(3,3) = 0.0d0  ! Columns = standard frame (e_x, e_y, e_z)
    integer          :: nops = 0           ! Number of stored operations
    type(symop_t),    allocatable :: ops(:)
    integer          :: nclasses = 0       ! Number of classes (0 for continuous)
    type(symclass_t), allocatable :: classes(:)
    type(chartab_t)  :: chartab            ! Exact real character table (finite groups)
    integer          :: neqv_class = 0     ! Number of symmetry-equivalent atom classes
    integer, allocatable :: eqv_natm(:)    ! Number of atoms in each class (1:neqv_class)
    integer, allocatable :: eqv_idx(:,:)   ! eqv_idx(k,c) = k-th atom in class c
    integer, allocatable :: atm_class(:)   ! atm_class(i) = class index of atom i
  end type sym_info_t

  ! Internal structure for radial-shell acceleration
  type :: atom_shells_t
    integer :: natoms = 0
    integer :: nelem = 0
    integer,      allocatable :: elem_z(:)     ! Distinct element tags (1:nelem)
    integer,      allocatable :: elem_start(:) ! Start index in order(:) for each elem
    integer,      allocatable :: elem_end(:)   ! End index in order(:) for each elem
    integer,      allocatable :: order(:)      ! Atom indices sorted by (elem, radius)
    integer,      allocatable :: atm_elem(:)   ! Element bucket index (1:nelem) per atom
    real(sym_wp), allocatable :: rad(:)        ! Distance of each atom from origin
    real(sym_wp), allocatable :: rad_sorted(:) ! rad(order(k))
    real(sym_wp)              :: r_max = 0.0d0
    real(sym_wp)              :: r_rms = 0.0d0
  end type atom_shells_t

  ! Internal candidate container for a tested point group
  type :: cand_group_t
    logical      :: valid = .false.
    integer      :: family = PG_FAM_C1
    integer      :: n = 1
    integer      :: order = 1
    real(sym_wp) :: axes(3,3) = 0.0d0
    real(sym_wp) :: max_err = 1.0d30
  end type cand_group_t

  ! Public API exports
  public :: sym_analyze
  public :: sym_symmetrize_coords
  public :: sym_get_abelian_subgroup
  public :: sym_print_summary
  public :: sym_free
  public :: sym_rotmat_axis
  public :: sym_reflmat_normal
  public :: sym_improtmat_axis

contains

!===============================================================================
! SECTION 1: PUBLIC HIGH-LEVEL INTERFACES
!===============================================================================

  !-----------------------------------------------------------------------------
  ! Subroutine: sym_analyze
  !
  ! Purpose:
  !   Performs complete point-group symmetry analysis of a finite molecular
  !   geometry: determines the exact highest algebraically closed point group,
  !   canonical Mulliken standard orientation frame, all symmetry operations
  !   with bijective atom permutations, conjugacy classes, exact analytical
  !   double-precision real character table, and symmetry-equivalent atom
  !   classes.
  !
  ! Arguments:
  !   natoms  (in)  : Number of atoms (>= 1).
  !   atnum   (in)  : Integer element/type tags of atoms, dimension(natoms).
  !                   Any integer values are supported (including 0 for Bq,
  !                   lanthanides, actinides, or custom integer atom types).
  !   coord   (in)  : Cartesian coordinates, dimension(3, natoms), in any
  !                   consistent length unit (e.g. Angstrom or Bohr).
  !                   Never modified by this subroutine.
  !   tol     (in)  : Distance tolerance for symmetry matching, in the SAME
  !                   length unit as coord (must be > 0; typical default is
  !                   0.01 Angstrom, or ~0.02 Bohr).
  !   info    (out) : Populated sym_info_t object containing full symmetry data.
  !                   Call sym_free(info) when done to release memory.
  !   ierr    (out) : Optional status code: 0 = success, 1 = invalid input.
  !-----------------------------------------------------------------------------
  subroutine sym_analyze(natoms, atnum, coord, tol, info, ierr)
    integer,           intent(in)            :: natoms
    integer,           intent(in)            :: atnum(natoms)
    real(sym_wp),      intent(in)            :: coord(3, natoms)
    real(sym_wp),      intent(in)            :: tol
    type(sym_info_t),  intent(out)           :: info
    integer,           intent(out), optional :: ierr

    real(sym_wp), allocatable :: xyz(:,:)
    type(atom_shells_t) :: sh
    type(cand_group_t)  :: best
    real(sym_wp) :: inertia(3,3), evals(3), evecs(3,3)
    real(sym_wp) :: tol_eff, origin(3), max_perp, err_inv
    real(sym_wp) :: v_axis(3), axes_lin(3,3), R_inv(3,3)
    integer, allocatable :: perm_inv(:)
    logical :: inv_ok, is_planar
    integer :: i

    call sym_free(info)
    if (present(ierr)) ierr = 0

    if (natoms < 1) then
      if (present(ierr)) ierr = 1
      return
    end if

    tol_eff = max(tol, 1.0d-10)
    info%natoms = natoms
    info%tol_used = tol_eff

    ! Compute geometric centroid (strictly invariant under all element-preserving
    ! O(3) operations and immune to zero/missing atomic weights).
    origin = 0.0d0
    do i = 1, natoms
      origin = origin + coord(:, i)
    end do
    origin = origin / real(natoms, sym_wp)
    info%origin = origin

    allocate(xyz(3, natoms))
    do i = 1, natoms
      xyz(:, i) = coord(:, i) - origin
    end do

    call build_atom_shells(natoms, atnum, xyz, sh)

    !---------------------------------------------------------------------------
    ! Case 1: Single atom or all atoms coincident at origin -> Kh
    !---------------------------------------------------------------------------
    if (natoms == 1 .or. sh%r_max <= tol_eff) then
      call build_continuous_group(PG_FAM_KH, natoms, atnum, xyz, sh, &
                                  eye3(), tol_eff, info)
      deallocate(xyz)
      call free_atom_shells(sh)
      return
    end if

    ! Compute geometric inertia tensor I = sum_i (|r_i|^2 E_3 - r_i r_i^T)
    call compute_inertia(natoms, xyz, inertia)
    call eig3x3_sym(inertia, evals, evecs)

    !---------------------------------------------------------------------------
    ! Case 2: Linear molecule -> Dinfh or Cinfv
    ! Check true perpendicular distance of every atom to the smallest-I axis.
    !---------------------------------------------------------------------------
    v_axis = evecs(:, 1)
    max_perp = 0.0d0
    do i = 1, natoms
      max_perp = max(max_perp, norm2(xyz(:, i) - dot_product(xyz(:, i), v_axis) * v_axis))
    end do
    if (max_perp <= tol_eff) then
      call build_frame_from_z(v_axis, axes_lin)
      allocate(perm_inv(natoms))
      R_inv = -eye3()
      call check_op_coord(natoms, atnum, xyz, sh, R_inv, tol_eff, inv_ok, perm_inv, err_inv)
      deallocate(perm_inv)
      if (inv_ok) then
        call build_continuous_group(PG_FAM_DINFH, natoms, atnum, xyz, sh, &
                                    axes_lin, tol_eff, info)
      else
        call build_continuous_group(PG_FAM_CINFV, natoms, atnum, xyz, sh, &
                                    axes_lin, tol_eff, info)
      end if
      deallocate(xyz)
      call free_atom_shells(sh)
      return
    end if

    !---------------------------------------------------------------------------
    ! Case 3: General non-linear 3D molecule (finite point group)
    !---------------------------------------------------------------------------
    ! Check planarity directly against the largest-I principal axis evecs(:,3).
    max_perp = 0.0d0
    do i = 1, natoms
      max_perp = max(max_perp, abs(dot_product(xyz(:, i), evecs(:, 3))))
    end do
    is_planar = (max_perp <= tol_eff)

    ! Initialize fallback candidate to C1
    best%valid = .true.
    best%family = PG_FAM_C1
    best%n = 1
    best%order = 1
    best%axes = evecs
    best%max_err = 0.0d0

    if (is_planar) then
      call search_planar_groups(natoms, atnum, xyz, sh, evecs, tol_eff, best)
    else
      call search_nonplanar_groups(natoms, atnum, xyz, sh, evals, evecs, tol_eff, best)
    end if

    ! Construct final exact verified group, classes, character table & orbits
    call finalize_finite_group(best, natoms, atnum, xyz, sh, tol_eff, info)

    deallocate(xyz)
    call free_atom_shells(sh)
  end subroutine sym_analyze

  !-----------------------------------------------------------------------------
  ! Subroutine: sym_symmetrize_coords
  !
  ! Purpose:
  !   Projects slightly noisy atomic coordinates onto the exact point group
  !   stored in info, via Reynolds averaging:
  !     r_sym(i) = origin + (1/|G|) * sum_{g in G} R_g^T * (r_{perm_g(i)} - origin)
  !   For linear groups (Cinfv/Dinfh), projects atoms onto the exact molecular
  !   axis and enforces exact inversion pairing for Dinfh. Useful for cleaning
  !   noisy geometries and for core-orbital real-space symmetry evaluation.
  !
  ! Arguments:
  !   info      (in)  : Populated sym_info_t from sym_analyze.
  !   coord     (in)  : Original coordinates, dimension(3, info%natoms).
  !   sym_coord (out) : Exact symmetrized coordinates, dimension(3, info%natoms),
  !                     in the same coordinate frame and units as coord.
  !-----------------------------------------------------------------------------
  subroutine sym_symmetrize_coords(info, coord, sym_coord)
    type(sym_info_t), intent(in)  :: info
    real(sym_wp),     intent(in)  :: coord(3, info%natoms)
    real(sym_wp),     intent(out) :: sym_coord(3, info%natoms)

    integer :: i, g, j, n
    real(sym_wp) :: r_shift(3), z_axis(3), proj, acc(3)

    n = info%natoms
    if (n < 1) return

    if (info%pg_family == PG_FAM_KH) then
      do i = 1, n
        sym_coord(:, i) = info%origin
      end do
      return
    end if

    if (info%is_linear) then
      z_axis = info%axes(:, 3)
      do i = 1, n
        r_shift = coord(:, i) - info%origin
        proj = dot_product(r_shift, z_axis)
        sym_coord(:, i) = info%origin + proj * z_axis
      end do
      if (info%pg_family == PG_FAM_DINFH .and. info%nops >= 2) then
        ! Operation 2 is inversion i for Dinfh
        do i = 1, n
          j = info%ops(2)%perm(i)
          if (i < j) then
            acc = 0.5d0 * ((sym_coord(:, i) - info%origin) - (sym_coord(:, j) - info%origin))
            sym_coord(:, i) = info%origin + acc
            sym_coord(:, j) = info%origin - acc
          else if (i == j) then
            sym_coord(:, i) = info%origin
          end if
        end do
      end if
      return
    end if

    ! Finite point group: exact Reynolds average over all group operations
    sym_coord = 0.0d0
    do i = 1, n
      acc = 0.0d0
      do g = 1, info%nops
        j = info%ops(g)%perm(i)
        r_shift = coord(:, j) - info%origin
        acc = acc + matmul(transpose(info%ops(g)%R), r_shift)
      end do
      sym_coord(:, i) = info%origin + acc / real(info%nops, sym_wp)
    end do
  end subroutine sym_symmetrize_coords

  !-----------------------------------------------------------------------------
  ! Subroutine: sym_get_abelian_subgroup
  !
  ! Purpose:
  !   Constructs the largest Abelian subgroup (D2h, C2h, C2v, D2, Cs, Ci, C2,
  !   or C1) of a previously analyzed point group, aligned cleanly to info's
  !   canonical orientation frame. Useful when orbital irreps are requested in
  !   an Abelian subgroup convention (as in Gaussian/ORCA/Molpro/Psi4).
  !
  ! Arguments:
  !   info     (in)  : Populated sym_info_t from sym_analyze.
  !   atnum    (in)  : Integer element tags, dimension(info%natoms).
  !   coord    (in)  : Original coordinates, dimension(3, info%natoms).
  !   sub_info (out) : Populated sym_info_t for the largest Abelian subgroup.
  !-----------------------------------------------------------------------------
  subroutine sym_get_abelian_subgroup(info, atnum, coord, sub_info)
    type(sym_info_t), intent(in)  :: info
    integer,          intent(in)  :: atnum(info%natoms)
    real(sym_wp),     intent(in)  :: coord(3, info%natoms)
    type(sym_info_t), intent(out) :: sub_info

    real(sym_wp), allocatable :: xyz(:,:)
    type(atom_shells_t) :: sh
    type(cand_group_t)  :: sub
    real(sym_wp) :: F(3,3), rot45(3,3), s2
    integer :: i, fam, n

    call sym_free(sub_info)
    if (info%natoms < 1) return

    allocate(xyz(3, info%natoms))
    do i = 1, info%natoms
      xyz(:, i) = coord(:, i) - info%origin
    end do
    call build_atom_shells(info%natoms, atnum, xyz, sh)

    fam = info%pg_family
    n = info%pg_n
    F = info%axes

    sub%valid = .true.
    sub%n = 1
    sub%axes = F

    select case (fam)
    case (PG_FAM_C1, PG_FAM_CS, PG_FAM_CI)
      sub%family = fam
      sub%n = 1
    case (PG_FAM_CN)
      if (mod(n, 2) == 0) then
        sub%family = PG_FAM_CN
        sub%n = 2
      else
        sub%family = PG_FAM_C1
        sub%n = 1
      end if
    case (PG_FAM_S2N)
      if (mod(n, 2) == 1) then
        sub%family = PG_FAM_CI
        sub%n = 1
      else
        sub%family = PG_FAM_CN
        sub%n = 2
      end if
    case (PG_FAM_CNH)
      if (mod(n, 2) == 0) then
        sub%family = PG_FAM_CNH
        sub%n = 2
      else
        sub%family = PG_FAM_CS
        sub%n = 1
      end if
    case (PG_FAM_CNV)
      if (mod(n, 2) == 0) then
        sub%family = PG_FAM_CNV
        sub%n = 2
      else
        ! Keep sigma_v(xz) as xy plane: e_z_new = e_y_old
        sub%family = PG_FAM_CS
        sub%n = 1
        sub%axes(:, 1) = F(:, 3)
        sub%axes(:, 2) = F(:, 1)
        sub%axes(:, 3) = F(:, 2)
      end if
    case (PG_FAM_DN)
      if (mod(n, 2) == 0) then
        sub%family = PG_FAM_DN
        sub%n = 2
      else
        ! Keep C2'(x) as z-axis
        sub%family = PG_FAM_CN
        sub%n = 2
        sub%axes(:, 1) = F(:, 2)
        sub%axes(:, 2) = F(:, 3)
        sub%axes(:, 3) = F(:, 1)
      end if
    case (PG_FAM_DNH)
      if (mod(n, 2) == 0) then
        sub%family = PG_FAM_DNH
        sub%n = 2
      else
        ! Dnh (odd n): C2'(x) + sigma_h(xy) + sigma_v(xz) -> C2v with z_new = x_old
        sub%family = PG_FAM_CNV
        sub%n = 2
        sub%axes(:, 1) = F(:, 2)
        sub%axes(:, 2) = F(:, 3)
        sub%axes(:, 3) = F(:, 1)
      end if
    case (PG_FAM_DND)
      if (mod(n, 2) == 1) then
        ! Dnd (odd n): C2'(x) + i + sigma_d(yz) -> C2h with z_new = x_old
        sub%family = PG_FAM_CNH
        sub%n = 2
        sub%axes(:, 1) = F(:, 2)
        sub%axes(:, 2) = F(:, 3)
        sub%axes(:, 3) = F(:, 1)
      else
        ! Dnd (even n): C2(z) + two sigma_d planes bisecting x/y at angle pi/(2n)
        ! Rotate x,y in standard frame by pi/(2n) so sigma_d lies on new xz, yz!
        ! Wait: for even n in Dnd, the n sigma_d planes are at angles (2k+1)*pi/(2n).
        ! Two of them are perpendicular iff n/2 is odd (D2d, D6d, ...)!
        ! If n/2 is even (D4d, D8d, ...), sigma_d planes are spaced by pi/n and none
        ! are at 90 deg apart, so largest Abelian subgroup is D2 (with C2' at x and y!).
        if (mod(n / 2, 2) == 1) then
          sub%family = PG_FAM_CNV
          sub%n = 2
          s2 = PI / real(2 * n, sym_wp)
          rot45 = sym_rotmat_axis((/ 0.0d0, 0.0d0, 1.0d0 /), s2)
          sub%axes = matmul(F, rot45)
        else
          sub%family = PG_FAM_DN
          sub%n = 2
        end if
      end if
    case (PG_FAM_T, PG_FAM_O, PG_FAM_I)
      sub%family = PG_FAM_DN
      sub%n = 2
    case (PG_FAM_TD)
      ! Td: C2(z) + sigma_d planes at +-45 deg -> C2v
      sub%family = PG_FAM_CNV
      sub%n = 2
      rot45 = sym_rotmat_axis((/ 0.0d0, 0.0d0, 1.0d0 /), 0.25d0 * PI)
      sub%axes = matmul(F, rot45)
    case (PG_FAM_TH, PG_FAM_OH, PG_FAM_IH, PG_FAM_DINFH, PG_FAM_KH)
      sub%family = PG_FAM_DNH
      sub%n = 2
    case (PG_FAM_CINFV)
      sub%family = PG_FAM_CNV
      sub%n = 2
    case default
      sub%family = PG_FAM_C1
      sub%n = 1
    end select

    sub_info%origin = info%origin
    sub_info%natoms = info%natoms
    sub_info%tol_used = info%tol_used
    call finalize_finite_group(sub, info%natoms, atnum, xyz, sh, info%tol_used, sub_info)

    deallocate(xyz)
    call free_atom_shells(sh)
  end subroutine sym_get_abelian_subgroup

  !-----------------------------------------------------------------------------
  ! Subroutine: sym_print_summary
  !
  ! Purpose:
  !   Prints a formatted summary of the point-group analysis results.
  !
  ! Arguments:
  !   info    (in) : Populated sym_info_t from sym_analyze.
  !   iunit   (in) : Optional Fortran output unit (default: standard output *).
  !   verbose (in) : Optional verbosity level: 0 = compact, 1 = standard (default),
  !                  2 = detailed (includes character table & all operations).
  !-----------------------------------------------------------------------------
  subroutine sym_print_summary(info, iunit, verbose)
    type(sym_info_t), intent(in)           :: info
    integer,          intent(in), optional :: iunit
    integer,          intent(in), optional :: verbose

    integer :: u, verb, ic, ir, k
    logical :: use_stdout

    use_stdout = .not. present(iunit)
    u = 6
    if (present(iunit)) u = iunit
    verb = 1
    if (present(verbose)) verb = verbose

    if (use_stdout) then
      write(*, '(a,a)') ' Point group: ', trim(info%pg_label)
      if (info%group_order > 0) then
        write(*, '(a,i0,a,es10.3)') ' Group order: ', info%group_order, &
             '   Max symmetry error: ', info%max_sym_err
      else
        write(*, '(a,es10.3)') ' Group order: infinite   Max symmetry error: ', info%max_sym_err
      end if
    else
      write(u, '(a,a)') ' Point group: ', trim(info%pg_label)
      if (info%group_order > 0) then
        write(u, '(a,i0,a,es10.3)') ' Group order: ', info%group_order, &
             '   Max symmetry error: ', info%max_sym_err
      else
        write(u, '(a,es10.3)') ' Group order: infinite   Max symmetry error: ', info%max_sym_err
      end if
    end if

    if (verb < 1) return

    if (use_stdout) then
      write(*, '(a,3f12.6)') ' Symmetry center: ', info%origin
      write(*, '(a,3f10.6)') ' Standard axis X: ', info%axes(:, 1)
      write(*, '(a,3f10.6)') ' Standard axis Y: ', info%axes(:, 2)
      write(*, '(a,3f10.6)') ' Standard axis Z: ', info%axes(:, 3)
      write(*, '(a,i0)')     ' Equivalent atom classes: ', info%neqv_class
      do ic = 1, info%neqv_class
        write(*, '(a,i4,a)', advance='no') '   Class ', ic, ':'
        do k = 1, info%eqv_natm(ic)
          write(*, '(1x,i0)', advance='no') info%eqv_idx(k, ic)
        end do
        write(*, *)
      end do
    else
      write(u, '(a,3f12.6)') ' Symmetry center: ', info%origin
      write(u, '(a,3f10.6)') ' Standard axis X: ', info%axes(:, 1)
      write(u, '(a,3f10.6)') ' Standard axis Y: ', info%axes(:, 2)
      write(u, '(a,3f10.6)') ' Standard axis Z: ', info%axes(:, 3)
      write(u, '(a,i0)')     ' Equivalent atom classes: ', info%neqv_class
      do ic = 1, info%neqv_class
        write(u, '(a,i4,a)', advance='no') '   Class ', ic, ':'
        do k = 1, info%eqv_natm(ic)
          write(u, '(1x,i0)', advance='no') info%eqv_idx(k, ic)
        end do
        write(u, *)
      end do
    end if

    if (verb >= 2 .and. info%chartab%nirrep > 0) then
      if (use_stdout) then
        write(*, '(/a)') ' Character table:'
        write(*, '(8x)', advance='no')
        do ic = 1, info%nclasses
          write(*, '(a9)', advance='no') adjustr(trim(info%classes(ic)%label))
        end do
        write(*, *)
        do ir = 1, info%chartab%nirrep
          write(*, '(2x,a6)', advance='no') adjustl(info%chartab%irrep_label(ir))
          do ic = 1, info%chartab%nclass
            write(*, '(f9.4)', advance='no') info%chartab%chi(ir, ic)
          end do
          write(*, *)
        end do
      else
        write(u, '(/a)') ' Character table:'
        write(u, '(8x)', advance='no')
        do ic = 1, info%nclasses
          write(u, '(a9)', advance='no') adjustr(trim(info%classes(ic)%label))
        end do
        write(u, *)
        do ir = 1, info%chartab%nirrep
          write(u, '(2x,a6)', advance='no') adjustl(info%chartab%irrep_label(ir))
          do ic = 1, info%chartab%nclass
            write(u, '(f9.4)', advance='no') info%chartab%chi(ir, ic)
          end do
          write(u, *)
        end do
      end if
    end if
  end subroutine sym_print_summary

  !-----------------------------------------------------------------------------
  ! Subroutine: sym_free
  !
  ! Purpose:
  !   Cleanly deallocates all dynamic arrays inside a sym_info_t object and
  !   resets its scalar fields to safe defaults.
  !-----------------------------------------------------------------------------
  subroutine sym_free(info)
    type(sym_info_t), intent(inout) :: info
    integer :: i

    if (allocated(info%ops)) then
      do i = 1, size(info%ops)
        if (allocated(info%ops(i)%perm)) deallocate(info%ops(i)%perm)
      end do
      deallocate(info%ops)
    end if
    if (allocated(info%classes)) then
      do i = 1, size(info%classes)
        if (allocated(info%classes(i)%op_idx)) deallocate(info%classes(i)%op_idx)
      end do
      deallocate(info%classes)
    end if
    if (allocated(info%chartab%irrep_label)) deallocate(info%chartab%irrep_label)
    if (allocated(info%chartab%irrep_dim)) deallocate(info%chartab%irrep_dim)
    if (allocated(info%chartab%is_complex_pair)) deallocate(info%chartab%is_complex_pair)
    if (allocated(info%chartab%proj_factor)) deallocate(info%chartab%proj_factor)
    if (allocated(info%chartab%chi)) deallocate(info%chartab%chi)
    if (allocated(info%eqv_natm)) deallocate(info%eqv_natm)
    if (allocated(info%eqv_idx)) deallocate(info%eqv_idx)
    if (allocated(info%atm_class)) deallocate(info%atm_class)

    info%pg_label = 'C1   '
    info%pg_family = PG_FAM_C1
    info%pg_n = 1
    info%natoms = 0
    info%group_order = 1
    info%is_linear = .false.
    info%is_atom = .false.
    info%is_abelian = .true.
    info%is_chiral = .true.
    info%is_polar = .true.
    info%tol_used = 0.0d0
    info%max_sym_err = 0.0d0
    info%origin = 0.0d0
    info%axes = eye3()
    info%nops = 0
    info%nclasses = 0
    info%chartab%nclass = 0
    info%chartab%nirrep = 0
    info%neqv_class = 0
  end subroutine sym_free

!===============================================================================
! SECTION 2: 3D LINEAR ALGEBRA & MATRIX CONSTRUCTORS
!===============================================================================

  !-----------------------------------------------------------------------------
  ! Function: sym_rotmat_axis
  !
  ! Purpose:
  !   Constructs the exact 3x3 proper rotation matrix (det = +1) for a
  !   right-handed rotation by angle (radians) around unit axis vector axis(3).
  !-----------------------------------------------------------------------------
  function sym_rotmat_axis(axis, angle) result(R)
    real(sym_wp), intent(in) :: axis(3), angle
    real(sym_wp) :: R(3,3)

    real(sym_wp) :: u(3), unorm, c, s, omc

    unorm = norm2(axis)
    if (unorm < 1.0d-14) then
      R = eye3()
      return
    end if
    u = axis / unorm
    c = cos(angle)
    s = sin(angle)
    omc = 1.0d0 - c

    R(1,1) = c + u(1)*u(1)*omc
    R(1,2) = u(1)*u(2)*omc - u(3)*s
    R(1,3) = u(1)*u(3)*omc + u(2)*s

    R(2,1) = u(2)*u(1)*omc + u(3)*s
    R(2,2) = c + u(2)*u(2)*omc
    R(2,3) = u(2)*u(3)*omc - u(1)*s

    R(3,1) = u(3)*u(1)*omc - u(2)*s
    R(3,2) = u(3)*u(2)*omc + u(1)*s
    R(3,3) = c + u(3)*u(3)*omc
  end function sym_rotmat_axis

  !-----------------------------------------------------------------------------
  ! Function: sym_reflmat_normal
  !
  ! Purpose:
  !   Constructs the exact 3x3 Householder reflection matrix (det = -1) across
  !   the mirror plane through the origin with unit normal vector normal(3).
  !-----------------------------------------------------------------------------
  function sym_reflmat_normal(normal) result(R)
    real(sym_wp), intent(in) :: normal(3)
    real(sym_wp) :: R(3,3)

    real(sym_wp) :: n(3), nnorm
    integer :: i, j

    nnorm = norm2(normal)
    if (nnorm < 1.0d-14) then
      R = eye3()
      return
    end if
    n = normal / nnorm
    R = eye3()
    do j = 1, 3
      do i = 1, 3
        R(i, j) = R(i, j) - 2.0d0 * n(i) * n(j)
      end do
    end do
  end function sym_reflmat_normal

  !-----------------------------------------------------------------------------
  ! Function: sym_improtmat_axis
  !
  ! Purpose:
  !   Constructs the exact 3x3 improper rotation matrix S(axis, angle) =
  !   sigma(axis) * C(axis, angle) (det = -1).
  !-----------------------------------------------------------------------------
  function sym_improtmat_axis(axis, angle) result(R)
    real(sym_wp), intent(in) :: axis(3), angle
    real(sym_wp) :: R(3,3)

    R = matmul(sym_reflmat_normal(axis), sym_rotmat_axis(axis, angle))
  end function sym_improtmat_axis

  ! 3x3 identity matrix
  pure function eye3() result(E)
    real(sym_wp) :: E(3,3)
    E = 0.0d0
    E(1,1) = 1.0d0
    E(2,2) = 1.0d0
    E(3,3) = 1.0d0
  end function eye3

  ! 3D vector cross product
  pure function cross3(a, b) result(c)
    real(sym_wp), intent(in) :: a(3), b(3)
    real(sym_wp) :: c(3)
    c(1) = a(2)*b(3) - a(3)*b(2)
    c(2) = a(3)*b(1) - a(1)*b(3)
    c(3) = a(1)*b(2) - a(2)*b(1)
  end function cross3

  ! Determinant of a 3x3 matrix
  pure function det3(A) result(d)
    real(sym_wp), intent(in) :: A(3,3)
    real(sym_wp) :: d
    d = A(1,1)*(A(2,2)*A(3,3) - A(2,3)*A(3,2)) &
      - A(1,2)*(A(2,1)*A(3,3) - A(2,3)*A(3,1)) &
      + A(1,3)*(A(2,1)*A(3,2) - A(2,2)*A(3,1))
  end function det3

  ! Greatest common divisor of two positive integers
  pure function gcd_int(a, b) result(g)
    integer, intent(in) :: a, b
    integer :: g, x, y, r
    x = abs(a)
    y = abs(b)
    do while (y /= 0)
      r = mod(x, y)
      x = y
      y = r
    end do
    g = max(x, 1)
  end function gcd_int

  !-----------------------------------------------------------------------------
  ! Exact Jacobi eigensolver for a 3x3 real symmetric matrix.
  ! Returns eigenvalues sorted ascending (evals(1) <= evals(2) <= evals(3)) and
  ! right-handed orthonormal eigenvectors in columns of evecs(3,3).
  !-----------------------------------------------------------------------------
  subroutine eig3x3_sym(A_in, evals, evecs)
    real(sym_wp), intent(in)  :: A_in(3,3)
    real(sym_wp), intent(out) :: evals(3)
    real(sym_wp), intent(out) :: evecs(3,3)

    real(sym_wp) :: A(3,3), V(3,3), off, tau, t, c, s, app, aqq, apq, aip, aiq, vip, viq
    real(sym_wp) :: scale, tmp_val, tmp_vec(3)
    integer :: sweep, p, q, i, j

    A = 0.5d0 * (A_in + transpose(A_in))
    scale = maxval(abs(A))
    V = eye3()
    if (scale < 1.0d-30) then
      evals = 0.0d0
      evecs = V
      return
    end if
    A = A / scale

    do sweep = 1, 50
      off = abs(A(1,2)) + abs(A(1,3)) + abs(A(2,3))
      if (off < 1.0d-15) exit
      do p = 1, 2
        do q = p + 1, 3
          apq = A(p, q)
          if (abs(apq) < 1.0d-16) cycle
          app = A(p, p)
          aqq = A(q, q)
          tau = (aqq - app) / (2.0d0 * apq)
          if (tau >= 0.0d0) then
            t = 1.0d0 / (tau + sqrt(1.0d0 + tau*tau))
          else
            t = -1.0d0 / (-tau + sqrt(1.0d0 + tau*tau))
          end if
          c = 1.0d0 / sqrt(1.0d0 + t*t)
          s = t * c

          A(p, p) = app - t * apq
          A(q, q) = aqq + t * apq
          A(p, q) = 0.0d0
          A(q, p) = 0.0d0

          do i = 1, 3
            if (i /= p .and. i /= q) then
              aip = A(i, p)
              aiq = A(i, q)
              A(i, p) = c * aip - s * aiq
              A(p, i) = A(i, p)
              A(i, q) = s * aip + c * aiq
              A(q, i) = A(i, q)
            end if
          end do

          do i = 1, 3
            vip = V(i, p)
            viq = V(i, q)
            V(i, p) = c * vip - s * viq
            V(i, q) = s * vip + c * viq
          end do
        end do
      end do
    end do

    evals(1) = A(1,1) * scale
    evals(2) = A(2,2) * scale
    evals(3) = A(3,3) * scale
    evecs = V

    ! Sort eigenvalues ascending
    do i = 1, 2
      do j = i + 1, 3
        if (evals(j) < evals(i)) then
          tmp_val = evals(i); evals(i) = evals(j); evals(j) = tmp_val
          tmp_vec = evecs(:, i); evecs(:, i) = evecs(:, j); evecs(:, j) = tmp_vec
        end if
      end do
    end do

    ! Enforce right-handedness (det = +1)
    if (det3(evecs) < 0.0d0) evecs(:, 3) = -evecs(:, 3)
  end subroutine eig3x3_sym

  ! Nearest right-handed orthogonal matrix to F_raw via symmetric polar factor:
  ! F = F_raw * (F_raw^T F_raw)^(-1/2).
  subroutine ortho_polar3x3(F_raw, F_orth)
    real(sym_wp), intent(in)  :: F_raw(3,3)
    real(sym_wp), intent(out) :: F_orth(3,3)

    real(sym_wp) :: G(3,3), evals(3), U(3,3), invsqrt(3,3)
    integer :: k

    G = matmul(transpose(F_raw), F_raw)
    call eig3x3_sym(G, evals, U)
    if (evals(1) < 1.0d-10) then
      call build_frame_from_zx(F_raw(:, 3), F_raw(:, 1), F_orth)
      return
    end if
    invsqrt = 0.0d0
    do k = 1, 3
      invsqrt = invsqrt + (1.0d0 / sqrt(evals(k))) * &
                spread(U(:, k), dim=2, ncopies=3) * spread(U(:, k), dim=1, ncopies=3)
    end do
    F_orth = matmul(F_raw, invsqrt)
    if (det3(F_orth) < 0.0d0) F_orth(:, 3) = -F_orth(:, 3)
  end subroutine ortho_polar3x3

  ! Construct an exact right-handed frame with column 3 along z_in
  subroutine build_frame_from_z(z_in, F)
    real(sym_wp), intent(in)  :: z_in(3)
    real(sym_wp), intent(out) :: F(3,3)

    real(sym_wp) :: z(3), x(3), y(3), trial(3)
    z = z_in / max(norm2(z_in), 1.0d-15)
    if (abs(z(1)) < 0.9d0) then
      trial = (/ 1.0d0, 0.0d0, 0.0d0 /)
    else
      trial = (/ 0.0d0, 1.0d0, 0.0d0 /)
    end if
    x = trial - dot_product(trial, z) * z
    x = x / norm2(x)
    y = cross3(z, x)
    F(:, 1) = x
    F(:, 2) = y
    F(:, 3) = z
  end subroutine build_frame_from_z

  ! Construct an exact right-handed frame with column 3 along z_in and
  ! column 1 aligned with the component of x_in perpendicular to z_in.
  subroutine build_frame_from_zx(z_in, x_in, F)
    real(sym_wp), intent(in)  :: z_in(3), x_in(3)
    real(sym_wp), intent(out) :: F(3,3)

    real(sym_wp) :: z(3), x(3), y(3), xn
    z = z_in / max(norm2(z_in), 1.0d-15)
    x = x_in - dot_product(x_in, z) * z
    xn = norm2(x)
    if (xn < 1.0d-10) then
      call build_frame_from_z(z, F)
      return
    end if
    x = x / xn
    y = cross3(z, x)
    F(:, 1) = x
    F(:, 2) = y
    F(:, 3) = z
  end subroutine build_frame_from_zx

  ! Compute geometric inertia tensor (unit weights) about origin
  subroutine compute_inertia(natoms, xyz, inertia)
    integer,      intent(in)  :: natoms
    real(sym_wp), intent(in)  :: xyz(3, natoms)
    real(sym_wp), intent(out) :: inertia(3,3)

    integer :: i
    real(sym_wp) :: x, y, z, r2

    inertia = 0.0d0
    do i = 1, natoms
      x = xyz(1, i); y = xyz(2, i); z = xyz(3, i)
      r2 = x*x + y*y + z*z
      inertia(1,1) = inertia(1,1) + (r2 - x*x)
      inertia(2,2) = inertia(2,2) + (r2 - y*y)
      inertia(3,3) = inertia(3,3) + (r2 - z*z)
      inertia(1,2) = inertia(1,2) - x*y
      inertia(1,3) = inertia(1,3) - x*z
      inertia(2,3) = inertia(2,3) - y*z
    end do
    inertia(2,1) = inertia(1,2)
    inertia(3,1) = inertia(1,3)
    inertia(3,2) = inertia(2,3)
  end subroutine compute_inertia

!===============================================================================
! SECTION 3: RADIAL SHELL INDEXING, BIJECTIVE CHECKING & AXIS REFINEMENT
!===============================================================================

  subroutine build_atom_shells(natoms, atnum, xyz, sh)
    integer,             intent(in)  :: natoms
    integer,             intent(in)  :: atnum(natoms)
    real(sym_wp),        intent(in)  :: xyz(3, natoms)
    type(atom_shells_t), intent(out) :: sh

    integer, allocatable :: z_uniq(:), counts(:), cursor(:)
    integer :: i, j, e, nz, lo, hi, idx
    real(sym_wp) :: r2sum, ri

    sh%natoms = natoms
    allocate(sh%rad(natoms), sh%atm_elem(natoms), sh%order(natoms), sh%rad_sorted(natoms))
    allocate(z_uniq(natoms))

    nz = 0
    r2sum = 0.0d0
    sh%r_max = 0.0d0
    do i = 1, natoms
      ri = norm2(xyz(:, i))
      sh%rad(i) = ri
      r2sum = r2sum + ri * ri
      if (ri > sh%r_max) sh%r_max = ri
      idx = 0
      do j = 1, nz
        if (z_uniq(j) == atnum(i)) then
          idx = j
          exit
        end if
      end do
      if (idx == 0) then
        nz = nz + 1
        z_uniq(nz) = atnum(i)
        idx = nz
      end if
      sh%atm_elem(i) = idx
    end do
    sh%r_rms = sqrt(r2sum / real(natoms, sym_wp))
    sh%nelem = nz

    allocate(sh%elem_z(nz), sh%elem_start(nz), sh%elem_end(nz))
    sh%elem_z = z_uniq(1:nz)
    deallocate(z_uniq)

    allocate(counts(nz), cursor(nz))
    counts = 0
    do i = 1, natoms
      counts(sh%atm_elem(i)) = counts(sh%atm_elem(i)) + 1
    end do

    sh%elem_start(1) = 1
    sh%elem_end(1) = counts(1)
    do e = 2, nz
      sh%elem_start(e) = sh%elem_end(e - 1) + 1
      sh%elem_end(e) = sh%elem_start(e) + counts(e) - 1
    end do

    cursor = sh%elem_start
    do i = 1, natoms
      e = sh%atm_elem(i)
      sh%order(cursor(e)) = i
      sh%rad_sorted(cursor(e)) = sh%rad(i)
      cursor(e) = cursor(e) + 1
    end do
    deallocate(counts, cursor)

    ! Sort each element bucket by ascending radius
    do e = 1, nz
      lo = sh%elem_start(e)
      hi = sh%elem_end(e)
      if (hi > lo) call quicksort_rad(sh%rad_sorted, sh%order, lo, hi)
    end do
  end subroutine build_atom_shells

  subroutine free_atom_shells(sh)
    type(atom_shells_t), intent(inout) :: sh
    if (allocated(sh%elem_z)) deallocate(sh%elem_z)
    if (allocated(sh%elem_start)) deallocate(sh%elem_start)
    if (allocated(sh%elem_end)) deallocate(sh%elem_end)
    if (allocated(sh%order)) deallocate(sh%order)
    if (allocated(sh%atm_elem)) deallocate(sh%atm_elem)
    if (allocated(sh%rad)) deallocate(sh%rad)
    if (allocated(sh%rad_sorted)) deallocate(sh%rad_sorted)
  end subroutine free_atom_shells

  recursive subroutine quicksort_rad(keys, vals, lo, hi)
    real(sym_wp), intent(inout) :: keys(:)
    integer,      intent(inout) :: vals(:)
    integer,      intent(in)    :: lo, hi

    real(sym_wp) :: pivot, tk
    integer :: i, j, tv

    if (hi - lo <= 16) then
      do i = lo + 1, hi
        tk = keys(i); tv = vals(i)
        j = i - 1
        do while (j >= lo)
          if (keys(j) <= tk) exit
          keys(j + 1) = keys(j)
          vals(j + 1) = vals(j)
          j = j - 1
        end do
        keys(j + 1) = tk
        vals(j + 1) = tv
      end do
      return
    end if

    pivot = keys((lo + hi) / 2)
    i = lo
    j = hi
    do
      do while (keys(i) < pivot)
        i = i + 1
      end do
      do while (keys(j) > pivot)
        j = j - 1
      end do
      if (i >= j) exit
      tk = keys(i); keys(i) = keys(j); keys(j) = tk
      tv = vals(i); vals(i) = vals(j); vals(j) = tv
      i = i + 1
      j = j - 1
    end do
    if (lo < j) call quicksort_rad(keys, vals, lo, j)
    if (j + 1 < hi) call quicksort_rad(keys, vals, j + 1, hi)
  end subroutine quicksort_rad

  !-----------------------------------------------------------------------------
  ! Verify whether 3x3 orthogonal matrix R maps every atom i to a unique
  ! same-element atom j = perm(i) within distance tol. Uses sorted radial
  ! windows for fast lookup and enforces strict bijection.
  !-----------------------------------------------------------------------------
  subroutine check_op_coord(natoms, atnum, xyz, sh, R, tol, valid, perm, max_err)
    integer,             intent(in)  :: natoms
    integer,             intent(in)  :: atnum(natoms)
    real(sym_wp),        intent(in)  :: xyz(3, natoms)
    type(atom_shells_t), intent(in)  :: sh
    real(sym_wp),        intent(in)  :: R(3,3)
    real(sym_wp),        intent(in)  :: tol
    logical,             intent(out) :: valid
    integer,             intent(out) :: perm(natoms)
    real(sym_wp),        intent(out) :: max_err

    integer :: i, j, k, e, lo, hi, mid, start_k, best_j, alt_j, prev_i
    real(sym_wp) :: r_rot(3), ri, r_lo, r_hi, d2, best_d2, alt_d2, tol2, tol_rad
    real(sym_wp) :: d2_prev_alt, d2_i_j
    integer :: inv_perm(natoms)
    real(sym_wp) :: r_prev_rot(3)
    logical :: resolved

    valid = .false.
    max_err = 0.0d0
    perm = 0
    inv_perm = 0
    tol2 = tol * tol
    tol_rad = tol + 1.0d-12

    do i = 1, natoms
      r_rot(1) = R(1,1)*xyz(1,i) + R(1,2)*xyz(2,i) + R(1,3)*xyz(3,i)
      r_rot(2) = R(2,1)*xyz(1,i) + R(2,2)*xyz(2,i) + R(2,3)*xyz(3,i)
      r_rot(3) = R(3,1)*xyz(1,i) + R(3,2)*xyz(2,i) + R(3,3)*xyz(3,i)

      e = sh%atm_elem(i)
      ri = sh%rad(i)
      r_lo = ri - tol_rad
      r_hi = ri + tol_rad

      ! Binary search for first atom in element e with rad >= r_lo
      lo = sh%elem_start(e)
      hi = sh%elem_end(e)
      do while (lo < hi)
        mid = (lo + hi) / 2
        if (sh%rad_sorted(mid) < r_lo) then
          lo = mid + 1
        else
          hi = mid
        end if
      end do
      start_k = lo

      best_j = 0
      best_d2 = tol2 + 1.0d0
      alt_j = 0
      alt_d2 = tol2 + 1.0d0

      do k = start_k, sh%elem_end(e)
        if (sh%rad_sorted(k) > r_hi) exit
        j = sh%order(k)
        d2 = (r_rot(1) - xyz(1,j))**2 + (r_rot(2) - xyz(2,j))**2 + (r_rot(3) - xyz(3,j))**2
        if (d2 <= tol2) then
          if (inv_perm(j) == 0) then
            if (d2 < best_d2) then
              best_d2 = d2
              best_j = j
            end if
          else
            if (d2 < alt_d2) then
              alt_d2 = d2
              alt_j = j
            end if
          end if
        end if
      end do

      if (best_j > 0) then
        perm(i) = best_j
        inv_perm(best_j) = i
        if (best_d2 > max_err) max_err = best_d2
      else if (alt_j > 0) then
        ! Rare collision when tol exceeds half the distance between two same-element atoms:
        ! try reassigning prev_i = inv_perm(alt_j) to another unused partner within tol.
        prev_i = inv_perm(alt_j)
        r_prev_rot = matmul(R, xyz(:, prev_i))
        resolved = .false.
        do k = start_k, sh%elem_end(e)
          if (sh%rad_sorted(k) > r_hi) exit
          j = sh%order(k)
          if (inv_perm(j) /= 0) cycle
          d2_prev_alt = sum((r_prev_rot - xyz(:, j))**2)
          if (d2_prev_alt <= tol2) then
            d2_i_j = alt_d2
            perm(prev_i) = j
            inv_perm(j) = prev_i
            perm(i) = alt_j
            inv_perm(alt_j) = i
            if (d2_prev_alt > max_err) max_err = d2_prev_alt
            if (d2_i_j > max_err) max_err = d2_i_j
            resolved = .true.
            exit
          end if
        end do
        if (.not. resolved) return
      else
        return
      end if
    end do

    ! Verify all element tags match (sanity check)
    if (any(atnum(perm) /= atnum)) return

    max_err = sqrt(max_err)
    valid = .true.
  end subroutine check_op_coord

  !-----------------------------------------------------------------------------
  ! Global least-squares axis/plane refinement subroutines using a verified perm
  !-----------------------------------------------------------------------------

  ! Exact LSQ mirror plane normal: smallest-eigenvalue eigenvector of
  ! A = sum_i (r_i r_{perm(i)}^T + r_{perm(i)} r_i^T).
  subroutine refine_sigma_normal(natoms, xyz, perm, n_init, n_ref)
    integer,      intent(in)  :: natoms, perm(natoms)
    real(sym_wp), intent(in)  :: xyz(3, natoms), n_init(3)
    real(sym_wp), intent(out) :: n_ref(3)

    real(sym_wp) :: A(3,3), evals(3), evecs(3,3), ri(3), rj(3)
    integer :: i, p, q

    A = 0.0d0
    do i = 1, natoms
      ri = xyz(:, i)
      rj = xyz(:, perm(i))
      do q = 1, 3
        do p = 1, 3
          A(p, q) = A(p, q) + ri(p)*rj(q) + rj(p)*ri(q)
        end do
      end do
    end do
    call eig3x3_sym(A, evals, evecs)
    ! Guard degenerate case where all atoms lie in plane and smallest two evals tie
    if (abs(evals(2) - evals(1)) < 1.0d-10 * max(1.0d0, abs(evals(3)))) then
      n_ref = n_init / max(norm2(n_init), 1.0d-15)
    else
      n_ref = evecs(:, 1)
      if (dot_product(n_ref, n_init) < 0.0d0) n_ref = -n_ref
    end if
  end subroutine refine_sigma_normal

  ! Exact LSQ C2 axis: largest-eigenvalue eigenvector of
  ! A = sum_i (r_i r_{perm(i)}^T + r_{perm(i)} r_i^T).
  subroutine refine_c2_axis(natoms, xyz, perm, u_init, u_ref)
    integer,      intent(in)  :: natoms, perm(natoms)
    real(sym_wp), intent(in)  :: xyz(3, natoms), u_init(3)
    real(sym_wp), intent(out) :: u_ref(3)

    real(sym_wp) :: A(3,3), evals(3), evecs(3,3), ri(3), rj(3)
    integer :: i, p, q

    A = 0.0d0
    do i = 1, natoms
      ri = xyz(:, i)
      rj = xyz(:, perm(i))
      do q = 1, 3
        do p = 1, 3
          A(p, q) = A(p, q) + ri(p)*rj(q) + rj(p)*ri(q)
        end do
      end do
    end do
    call eig3x3_sym(A, evals, evecs)
    if (abs(evals(3) - evals(2)) < 1.0d-10 * max(1.0d0, abs(evals(3)))) then
      u_ref = u_init / max(norm2(u_init), 1.0d-15)
    else
      u_ref = evecs(:, 3)
      if (dot_product(u_ref, u_init) < 0.0d0) u_ref = -u_ref
    end if
  end subroutine refine_c2_axis

  ! Exact LSQ Cn (n >= 3) axis: smallest-eigenvalue eigenvector of
  ! B = sum_i (r_{perm(i)} - r_i)(r_{perm(i)} - r_i)^T.
  subroutine refine_cn_axis(natoms, xyz, perm, u_init, u_ref)
    integer,      intent(in)  :: natoms, perm(natoms)
    real(sym_wp), intent(in)  :: xyz(3, natoms), u_init(3)
    real(sym_wp), intent(out) :: u_ref(3)

    real(sym_wp) :: B(3,3), evals(3), evecs(3,3), d(3)
    integer :: i, p, q

    B = 0.0d0
    do i = 1, natoms
      d = xyz(:, perm(i)) - xyz(:, i)
      do q = 1, 3
        do p = 1, 3
          B(p, q) = B(p, q) + d(p) * d(q)
        end do
      end do
    end do
    call eig3x3_sym(B, evals, evecs)
    if (evals(2) < 1.0d-10 * max(1.0d0, evals(3))) then
      u_ref = u_init / max(norm2(u_init), 1.0d-15)
    else
      u_ref = evecs(:, 1)
      if (dot_product(u_ref, u_init) < 0.0d0) u_ref = -u_ref
    end if
  end subroutine refine_cn_axis

  ! Exact LSQ S_{2n} axis: smallest-eigenvalue eigenvector of
  ! B = sum_i (r_{perm(i)} + r_i)(r_{perm(i)} + r_i)^T.
  subroutine refine_s2n_axis(natoms, xyz, perm, u_init, u_ref)
    integer,      intent(in)  :: natoms, perm(natoms)
    real(sym_wp), intent(in)  :: xyz(3, natoms), u_init(3)
    real(sym_wp), intent(out) :: u_ref(3)

    real(sym_wp) :: B(3,3), evals(3), evecs(3,3), s(3)
    integer :: i, p, q

    B = 0.0d0
    do i = 1, natoms
      s = xyz(:, perm(i)) + xyz(:, i)
      do q = 1, 3
        do p = 1, 3
          B(p, q) = B(p, q) + s(p) * s(q)
        end do
      end do
    end do
    call eig3x3_sym(B, evals, evecs)
    if (evals(2) < 1.0d-10 * max(1.0d0, evals(3))) then
      u_ref = u_init / max(norm2(u_init), 1.0d-15)
    else
      u_ref = evecs(:, 1)
      if (dot_product(u_ref, u_init) < 0.0d0) u_ref = -u_ref
    end if
  end subroutine refine_s2n_axis

!===============================================================================
! SECTION 4: CANDIDATE DISCOVERY & ARBITRARY-ORDER ROTATION DETECTION
!===============================================================================

  ! Update best verified candidate if cand has higher order (or same order and
  ! strictly smaller symmetry error).
  subroutine update_best_candidate(cand, best)
    type(cand_group_t), intent(in)    :: cand
    type(cand_group_t), intent(inout) :: best

    if (.not. cand%valid) return
    if (.not. best%valid .or. cand%order > best%order .or. &
        (cand%order == best%order .and. cand%max_err < best%max_err - 1.0d-12)) then
      best = cand
    end if
  end subroutine update_best_candidate

  ! Extract up to 3 minimal radial shells whose union spans non-degenerate 3D
  ! (or 2D if planar). Returns shell atom lists packed into shell_atms(1:n_tot)
  ! with boundaries shell_beg(1:nshell) .. shell_end(1:nshell).
  subroutine select_minimal_shells(natoms, xyz, sh, tol, nshell, shell_beg, shell_end, shell_atms)
    integer,             intent(in)  :: natoms
    real(sym_wp),        intent(in)  :: xyz(3, natoms)
    type(atom_shells_t), intent(in)  :: sh
    real(sym_wp),        intent(in)  :: tol
    integer,             intent(out) :: nshell
    integer,             intent(out) :: shell_beg(3), shell_end(3)
    integer, allocatable, intent(out):: shell_atms(:)

    integer, allocatable :: cl_beg(:), cl_end(:), cl_size(:), cl_used(:)
    integer :: ncl, e, k, k0, best_c, i, j, pos, idx, dim_span
    real(sym_wp) :: r0, tol_sh, v1(3), v2(3), nrm(3), d_line, d_plane
    logical :: adds_dim

    allocate(cl_beg(natoms), cl_end(natoms), cl_size(natoms))
    ncl = 0
    tol_sh = 2.0d0 * tol + 1.0d-10

    ! Partition non-origin atoms within each element into radial clusters
    do e = 1, sh%nelem
      k = sh%elem_start(e)
      do while (k <= sh%elem_end(e))
        if (sh%rad_sorted(k) <= tol) then
          k = k + 1
          cycle
        end if
        k0 = k
        r0 = sh%rad_sorted(k)
        do while (k < sh%elem_end(e))
          if (sh%rad_sorted(k + 1) - r0 > tol_sh) exit
          k = k + 1
        end do
        ncl = ncl + 1
        cl_beg(ncl) = k0
        cl_end(ncl) = k
        cl_size(ncl) = k - k0 + 1
        k = k + 1
      end do
    end do

    nshell = 0
    shell_beg = 0
    shell_end = 0
    allocate(shell_atms(natoms))
    if (ncl == 0) return

    allocate(cl_used(ncl))
    cl_used = 0
    pos = 0
    dim_span = 0
    v1 = 0.0d0
    v2 = 0.0d0
    nrm = 0.0d0

    ! Greedily choose smallest unused shell that increases spatial dimension (up to 3)
    do while (nshell < 3 .and. dim_span < 3)
      best_c = 0
      do i = 1, ncl
        if (cl_used(i) /= 0) cycle
        ! Prefer shells of size >= 2 first when searching symmetry pairs; if none left,
        ! size-1 shells are still allowed to establish directions.
        adds_dim = .false.
        do j = cl_beg(i), cl_end(i)
          idx = sh%order(j)
          if (dim_span == 0) then
            adds_dim = .true.; exit
          else if (dim_span == 1) then
            d_line = norm2(cross3(xyz(:, idx), v1))
            if (d_line > tol) then
              adds_dim = .true.; exit
            end if
          else if (dim_span == 2) then
            d_plane = abs(dot_product(xyz(:, idx), nrm))
            if (d_plane > tol) then
              adds_dim = .true.; exit
            end if
          end if
        end do
        if (.not. adds_dim) cycle

        if (best_c == 0) then
          best_c = i
        else
          ! Prefer size >= 2 over size == 1; among size >= 2, prefer smallest size
          if (cl_size(best_c) == 1 .and. cl_size(i) >= 2) then
            best_c = i
          else if ((cl_size(best_c) >= 2 .and. cl_size(i) >= 2) .or. &
                   (cl_size(best_c) == 1 .and. cl_size(i) == 1)) then
            if (cl_size(i) < cl_size(best_c)) best_c = i
          end if
        end if
      end do

      if (best_c == 0) exit
      cl_used(best_c) = 1
      nshell = nshell + 1
      shell_beg(nshell) = pos + 1
      do j = cl_beg(best_c), cl_end(best_c)
        pos = pos + 1
        shell_atms(pos) = sh%order(j)
      end do
      shell_end(nshell) = pos

      ! Re-evaluate current spatial span of chosen shells
      do j = shell_beg(nshell), shell_end(nshell)
        idx = shell_atms(j)
        if (dim_span == 0) then
          v1 = xyz(:, idx) / max(norm2(xyz(:, idx)), 1.0d-15)
          dim_span = 1
        else if (dim_span == 1) then
          v2 = cross3(v1, xyz(:, idx))
          if (norm2(v2) > tol) then
            nrm = v2 / norm2(v2)
            dim_span = 2
          end if
        else if (dim_span == 2) then
          if (abs(dot_product(xyz(:, idx), nrm)) > tol) then
            dim_span = 3
            exit
          end if
        end if
      end do
    end do

    deallocate(cl_beg, cl_end, cl_size, cl_used)
  end subroutine select_minimal_shells

  !-----------------------------------------------------------------------------
  ! Determine the highest proper rotation order n >= 2 about a given unit axis u
  ! (supports ARBITRARY n, e.g. n = 2..999). Returns n_best = 1 if no proper
  ! rotation exists about u. Refines u_ref by least-squares if n_best >= 2.
  !-----------------------------------------------------------------------------
  subroutine find_highest_cn_on_axis(natoms, atnum, xyz, sh, u_in, tol, &
                                     n_best, u_ref, err_best)
    integer,             intent(in)  :: natoms
    integer,             intent(in)  :: atnum(natoms)
    real(sym_wp),        intent(in)  :: xyz(3, natoms)
    type(atom_shells_t), intent(in)  :: sh
    real(sym_wp),        intent(in)  :: u_in(3), tol
    integer,             intent(out) :: n_best
    real(sym_wp),        intent(out) :: u_ref(3)
    real(sym_wp),        intent(out) :: err_best

    real(sym_wp) :: u(3), F(3,3), x1, y1, z1, rperp, r_ref, z_ref, phi0, phi1, dphi
    real(sym_wp) :: R(3,3), err_try, err_ref, u_try(3), tol_ring
    integer :: i, e, k, idx, best_ring_sz, best_anchor, ring_sz, m, k_try
    integer :: cands(64), ncand, c, j
    integer, allocatable :: ring_idx(:), perm(:)
    logical :: ok, ok_ref, already

    n_best = 1
    u = u_in / max(norm2(u_in), 1.0d-15)
    u_ref = u
    err_best = 1.0d30

    call build_frame_from_z(u, F)
    tol_ring = 2.0d0 * tol + 1.0d-10

    ! Find the smallest off-axis ring of atoms sharing (element, r_perp, z)
    best_ring_sz = natoms + 1
    best_anchor = 0
    allocate(ring_idx(natoms), perm(natoms))

    do i = 1, natoms
      z1 = dot_product(xyz(:, i), u)
      x1 = dot_product(xyz(:, i), F(:, 1))
      y1 = dot_product(xyz(:, i), F(:, 2))
      rperp = hypot(x1, y1)
      if (rperp <= tol) cycle

      e = sh%atm_elem(i)
      ring_sz = 0
      do k = sh%elem_start(e), sh%elem_end(e)
        idx = sh%order(k)
        if (abs(sh%rad(idx) - sh%rad(i)) > tol_ring) cycle
        if (abs(dot_product(xyz(:, idx), u) - z1) > tol_ring) cycle
        ring_sz = ring_sz + 1
      end do

      if (ring_sz >= 2 .and. ring_sz < best_ring_sz) then
        best_ring_sz = ring_sz
        best_anchor = i
      else if (ring_sz == 1) then
        ! An off-axis atom with NO partner in its (element, r, z) ring makes any
        ! proper rotation C_n (n >= 2) about u impossible!
        deallocate(ring_idx, perm)
        return
      end if
    end do

    if (best_anchor == 0) then
      deallocate(ring_idx, perm)
      return
    end if

    ! Gather all atoms in the minimal off-axis ring
    z_ref = dot_product(xyz(:, best_anchor), u)
    r_ref = sh%rad(best_anchor)
    e = sh%atm_elem(best_anchor)
    m = 0
    do k = sh%elem_start(e), sh%elem_end(e)
      idx = sh%order(k)
      if (abs(sh%rad(idx) - r_ref) > tol_ring) cycle
      if (abs(dot_product(xyz(:, idx), u) - z_ref) > tol_ring) cycle
      m = m + 1
      ring_idx(m) = idx
    end do

    ! Collect candidate rotation orders from:
    ! (a) all integer divisors k >= 2 of ring size m, and
    ! (b) integer orders k = nint(2*pi / dphi) observed directly from azimuthal gaps.
    ncand = 0
    do k_try = m, 2, -1
      if (mod(m, k_try) == 0) then
        if (ncand < size(cands)) then
          ncand = ncand + 1
          cands(ncand) = k_try
        end if
      end if
    end do

    x1 = dot_product(xyz(:, best_anchor), F(:, 1))
    y1 = dot_product(xyz(:, best_anchor), F(:, 2))
    rperp = hypot(x1, y1)
    phi0 = atan2(y1, x1)

    do j = 1, m
      idx = ring_idx(j)
      if (idx == best_anchor) cycle
      phi1 = atan2(dot_product(xyz(:, idx), F(:, 2)), dot_product(xyz(:, idx), F(:, 1)))
      dphi = modulo(phi1 - phi0, TWOPI)
      if (dphi > 1.0d-6 .and. dphi <= PI + 1.0d-4) then
        k_try = nint(TWOPI / dphi)
        if (k_try >= 2 .and. k_try <= m) then
          if (abs(dphi - TWOPI / real(k_try, sym_wp)) * rperp <= 2.5d0 * tol + 1.0d-8) then
            already = .false.
            do c = 1, ncand
              if (cands(c) == k_try) then
                already = .true.; exit
              end if
            end do
            if (.not. already .and. ncand < size(cands)) then
              ncand = ncand + 1
              cands(ncand) = k_try
            end if
          end if
        end if
      end if
    end do

    ! Sort candidates descending so the first verified order is the highest
    do i = 1, ncand - 1
      do j = i + 1, ncand
        if (cands(j) > cands(i)) then
          k_try = cands(i); cands(i) = cands(j); cands(j) = k_try
        end if
      end do
    end do

    do c = 1, ncand
      k_try = cands(c)
      R = sym_rotmat_axis(u, TWOPI / real(k_try, sym_wp))
      call check_op_coord(natoms, atnum, xyz, sh, R, tol, ok, perm, err_try)
      if (ok) then
        if (k_try == 2) then
          call refine_c2_axis(natoms, xyz, perm, u, u_try)
        else
          call refine_cn_axis(natoms, xyz, perm, u, u_try)
        end if
        R = sym_rotmat_axis(u_try, TWOPI / real(k_try, sym_wp))
        call check_op_coord(natoms, atnum, xyz, sh, R, tol, ok_ref, perm, err_ref)
        if (ok_ref .and. err_ref <= err_try + 1.0d-12) then
          u_ref = u_try
          err_best = err_ref
        else
          u_ref = u
          err_best = err_try
        end if
        n_best = k_try
        exit
      end if
    end do

    deallocate(ring_idx, perm)
  end subroutine find_highest_cn_on_axis

  !-----------------------------------------------------------------------------
  ! Search for a perpendicular C2 axis in the plane orthogonal to unit axis u_z.
  ! Uses O(m) anchor pairing on the smallest off-axis shell.
  !-----------------------------------------------------------------------------
  subroutine find_perp_c2(natoms, atnum, xyz, sh, u_z, tol, found, u_x, err_out)
    integer,             intent(in)  :: natoms
    integer,             intent(in)  :: atnum(natoms)
    real(sym_wp),        intent(in)  :: xyz(3, natoms)
    type(atom_shells_t), intent(in)  :: sh
    real(sym_wp),        intent(in)  :: u_z(3), tol
    logical,             intent(out) :: found
    real(sym_wp),        intent(out) :: u_x(3), err_out

    integer :: i, k, e, idx, anchor, best_sz, sz
    real(sym_wp) :: z0, r0, tol_sh, p0(3), pj(3), cand(3), cn, u_try(3), R(3,3), err_try
    integer, allocatable :: perm(:)
    logical :: ok

    found = .false.
    u_x = 0.0d0
    err_out = 1.0d30
    tol_sh = 2.0d0 * tol + 1.0d-10

    ! Pick smallest off-axis shell with atoms having z_j ~= -z_i
    best_sz = natoms + 1
    anchor = 0
    do i = 1, natoms
      p0 = xyz(:, i) - dot_product(xyz(:, i), u_z) * u_z
      if (norm2(p0) <= tol) cycle
      z0 = dot_product(xyz(:, i), u_z)
      e = sh%atm_elem(i)
      sz = 0
      do k = sh%elem_start(e), sh%elem_end(e)
        idx = sh%order(k)
        if (abs(sh%rad(idx) - sh%rad(i)) > tol_sh) cycle
        if (abs(dot_product(xyz(:, idx), u_z) + z0) > tol_sh) cycle
        sz = sz + 1
      end do
      if (sz == 0) return
      if (sz < best_sz) then
        best_sz = sz
        anchor = i
      end if
    end do

    if (anchor == 0) return

    allocate(perm(natoms))
    z0 = dot_product(xyz(:, anchor), u_z)
    r0 = sh%rad(anchor)
    p0 = xyz(:, anchor) - z0 * u_z
    e = sh%atm_elem(anchor)

    do k = sh%elem_start(e), sh%elem_end(e)
      idx = sh%order(k)
      if (abs(sh%rad(idx) - r0) > tol_sh) cycle
      if (abs(dot_product(xyz(:, idx), u_z) + z0) > tol_sh) cycle
      pj = xyz(:, idx) - dot_product(xyz(:, idx), u_z) * u_z
      cand = p0 + pj
      cn = norm2(cand)
      if (cn > tol) then
        cand = cand / cn
      else
        ! Antipodal in the xy plane: candidate C2 is perpendicular to p0 inside xy plane
        cand = cross3(u_z, p0)
        cn = norm2(cand)
        if (cn <= 1.0d-12) cycle
        cand = cand / cn
      end if

      R = sym_rotmat_axis(cand, PI)
      call check_op_coord(natoms, atnum, xyz, sh, R, tol, ok, perm, err_try)
      if (ok) then
        call refine_c2_axis(natoms, xyz, perm, cand, u_try)
        ! Project strictly perpendicular to u_z
        u_try = u_try - dot_product(u_try, u_z) * u_z
        if (norm2(u_try) > 1.0d-12) then
          u_try = u_try / norm2(u_try)
          R = sym_rotmat_axis(u_try, PI)
          call check_op_coord(natoms, atnum, xyz, sh, R, tol, ok, perm, err_try)
          if (ok .and. err_try < err_out) then
            found = .true.
            u_x = u_try
            err_out = err_try
          end if
        end if
      end if
    end do

    deallocate(perm)
  end subroutine find_perp_c2

  !-----------------------------------------------------------------------------
  ! Search for a vertical mirror plane containing unit axis u_z.
  ! Returns plane normal n_perp (perpendicular to u_z).
  !-----------------------------------------------------------------------------
  subroutine find_vertical_sigma(natoms, atnum, xyz, sh, u_z, tol, found, n_perp, err_out)
    integer,             intent(in)  :: natoms
    integer,             intent(in)  :: atnum(natoms)
    real(sym_wp),        intent(in)  :: xyz(3, natoms)
    type(atom_shells_t), intent(in)  :: sh
    real(sym_wp),        intent(in)  :: u_z(3), tol
    logical,             intent(out) :: found
    real(sym_wp),        intent(out) :: n_perp(3), err_out

    integer :: i, k, e, idx, anchor, best_sz, sz
    real(sym_wp) :: z0, r0, tol_sh, p0(3), pj(3), cand(3), cn, n_try(3), R(3,3), err_try
    integer, allocatable :: perm(:)
    logical :: ok

    found = .false.
    n_perp = 0.0d0
    err_out = 1.0d30
    tol_sh = 2.0d0 * tol + 1.0d-10

    best_sz = natoms + 1
    anchor = 0
    do i = 1, natoms
      p0 = xyz(:, i) - dot_product(xyz(:, i), u_z) * u_z
      if (norm2(p0) <= tol) cycle
      z0 = dot_product(xyz(:, i), u_z)
      e = sh%atm_elem(i)
      sz = 0
      do k = sh%elem_start(e), sh%elem_end(e)
        idx = sh%order(k)
        if (abs(sh%rad(idx) - sh%rad(i)) > tol_sh) cycle
        if (abs(dot_product(xyz(:, idx), u_z) - z0) > tol_sh) cycle
        sz = sz + 1
      end do
      if (sz < best_sz) then
        best_sz = sz
        anchor = i
      end if
    end do

    if (anchor == 0) return

    allocate(perm(natoms))
    z0 = dot_product(xyz(:, anchor), u_z)
    r0 = sh%rad(anchor)
    p0 = xyz(:, anchor) - z0 * u_z
    e = sh%atm_elem(anchor)

    do k = sh%elem_start(e), sh%elem_end(e)
      idx = sh%order(k)
      if (abs(sh%rad(idx) - r0) > tol_sh) cycle
      if (abs(dot_product(xyz(:, idx), u_z) - z0) > tol_sh) cycle
      pj = xyz(:, idx) - dot_product(xyz(:, idx), u_z) * u_z
      if (idx == anchor) then
        ! Anchor lies IN the vertical mirror plane: normal is u_z x p0
        cand = cross3(u_z, p0)
      else
        cand = p0 - pj
      end if
      cn = norm2(cand)
      if (cn <= tol) cycle
      cand = cand / cn

      R = sym_reflmat_normal(cand)
      call check_op_coord(natoms, atnum, xyz, sh, R, tol, ok, perm, err_try)
      if (ok) then
        call refine_sigma_normal(natoms, xyz, perm, cand, n_try)
        n_try = n_try - dot_product(n_try, u_z) * u_z
        if (norm2(n_try) > 1.0d-12) then
          n_try = n_try / norm2(n_try)
          R = sym_reflmat_normal(n_try)
          call check_op_coord(natoms, atnum, xyz, sh, R, tol, ok, perm, err_try)
          if (ok .and. err_try < err_out) then
            found = .true.
            n_perp = n_try
            err_out = err_try
          end if
        end if
      end if
    end do

    deallocate(perm)
  end subroutine find_vertical_sigma

  !-----------------------------------------------------------------------------
  ! Search all valid point groups for a planar non-linear molecule.
  ! Possible groups: Dnh (n >= 2), Cnh (n >= 2), C2v (in-plane C2), Cs.
  !-----------------------------------------------------------------------------
  subroutine search_planar_groups(natoms, atnum, xyz, sh, evecs, tol, best)
    integer,             intent(in)    :: natoms
    integer,             intent(in)    :: atnum(natoms)
    real(sym_wp),        intent(in)    :: xyz(3, natoms)
    type(atom_shells_t), intent(in)    :: sh
    real(sym_wp),        intent(in)    :: evecs(3,3), tol
    type(cand_group_t),  intent(inout) :: best

    real(sym_wp) :: n_mol(3), u_z(3), u_x(3), F(3,3), err_cn, err_c2, R_sig(3,3)
    integer :: n_ord
    logical :: ok_c2, ok_sig
    integer, allocatable :: perm(:)
    type(cand_group_t) :: cand

    n_mol = evecs(:, 3)
    ! Refine molecular plane normal cleanly
    allocate(perm(natoms))
    R_sig = sym_reflmat_normal(n_mol)
    call check_op_coord(natoms, atnum, xyz, sh, R_sig, tol, ok_sig, perm, err_cn)
    if (ok_sig) then
      call build_frame_from_z(n_mol, F)
      call try_verify_group(PG_FAM_CS, 1, F, natoms, atnum, xyz, sh, tol, cand)
      call update_best_candidate(cand, best)
    end if
    deallocate(perm)

    ! Check proper rotation C_n about molecular plane normal n_mol
    call find_highest_cn_on_axis(natoms, atnum, xyz, sh, n_mol, tol, n_ord, u_z, err_cn)

    if (n_ord >= 2) then
      ! Check for in-plane C2 axis -> Dnh; otherwise Cnh
      call find_perp_c2(natoms, atnum, xyz, sh, u_z, tol, ok_c2, u_x, err_c2)
      if (ok_c2) then
        call build_frame_from_zx(u_z, u_x, F)
        call canonicalize_axial_frame(PG_FAM_DNH, n_ord, .true., natoms, atnum, xyz, tol, F)
        call try_verify_group(PG_FAM_DNH, n_ord, F, natoms, atnum, xyz, sh, tol, cand)
        call update_best_candidate(cand, best)
      end if
      call build_frame_from_z(u_z, F)
      call try_verify_group(PG_FAM_CNH, n_ord, F, natoms, atnum, xyz, sh, tol, cand)
      call update_best_candidate(cand, best)
    end if

    ! If no C_n >= 2 perpendicular to the molecular plane, check for an in-plane
    ! C2 axis (planar C2v, e.g. H2O, H2CO, furan, pyridine).
    if (best%order < 4) then
      call find_perp_c2(natoms, atnum, xyz, sh, n_mol, tol, ok_c2, u_x, err_c2)
      if (ok_c2) then
        ! Mulliken convention for planar C2v: z = in-plane C2, x = plane normal (yz = mol plane)
        call build_frame_from_zx(u_x, n_mol, F)
        call try_verify_group(PG_FAM_CNV, 2, F, natoms, atnum, xyz, sh, tol, cand)
        call update_best_candidate(cand, best)
      end if
    end if
  end subroutine search_planar_groups

  !-----------------------------------------------------------------------------
  ! Search all valid point groups for a non-planar 3D molecule:
  !   1) If spherical top (within generous adaptive inertia tolerance), search
  !      cubic/icosahedral groups (Ih, I, Oh, O, Td, Th, T).
  !   2) Always test axial & low-symmetry candidates (including accidental
  !      spherical/symmetric tops) if no higher-order polyhedral group matched.
  !-----------------------------------------------------------------------------
  subroutine search_nonplanar_groups(natoms, atnum, xyz, sh, evals, evecs, tol, best)
    integer,             intent(in)    :: natoms
    integer,             intent(in)    :: atnum(natoms)
    real(sym_wp),        intent(in)    :: xyz(3, natoms)
    type(atom_shells_t), intent(in)    :: sh
    real(sym_wp),        intent(in)    :: evals(3), evecs(3,3), tol
    type(cand_group_t),  intent(inout) :: best

    real(sym_wp) :: itol, rel_sph, rel_12, rel_23
    logical :: is_sph, is_symtop
    integer :: nshell, shell_beg(3), shell_end(3)
    integer, allocatable :: shell_atms(:)

    ! Adaptive inertia degeneracy tolerance: generous so noisy symmetric/spherical
    ! tops never get misclassified prematurely.
    if (sh%r_rms > 1.0d-12) then
      itol = max(0.05d0, min(0.45d0, 8.0d0 * tol / sh%r_rms))
    else
      itol = 0.45d0
    end if

    rel_sph = (evals(3) - evals(1)) / max(evals(3), 1.0d-15)
    rel_12  = (evals(2) - evals(1)) / max(evals(3), 1.0d-15)
    rel_23  = (evals(3) - evals(2)) / max(evals(3), 1.0d-15)

    is_sph    = (rel_sph <= itol)
    is_symtop = (.not. is_sph) .and. (rel_12 <= itol .or. rel_23 <= itol)

    call select_minimal_shells(natoms, xyz, sh, tol, nshell, shell_beg, shell_end, shell_atms)

    ! 1. Spherical-top polyhedral search (Ih, I, Oh, O, Td, Th, T)
    if (is_sph) then
      call search_polyhedral_groups(natoms, atnum, xyz, sh, evecs, &
                                    nshell, shell_beg, shell_end, shell_atms, tol, best)
      if (best%order >= 12) then
        deallocate(shell_atms)
        return
      end if
    end if

    ! 2. Axial & low-symmetry search (handles symmetric tops, asymmetric tops,
    !    and accidental spherical tops cleanly).
    call search_axial_and_low_groups(natoms, atnum, xyz, sh, evecs, &
                                     is_sph, is_symtop, nshell, shell_beg, &
                                     shell_end, shell_atms, tol, best)

    deallocate(shell_atms)
  end subroutine search_nonplanar_groups

  !-----------------------------------------------------------------------------
  ! Discover candidate higher-order proper axes (n >= 3) inside spherical tops
  ! using atom unit vectors + 2 near-orthogonal anchors' equal-distance pairs,
  ! then verify Ih, I, Oh, O, Td, Th, T in exact canonical frames.
  !-----------------------------------------------------------------------------
  subroutine search_polyhedral_groups(natoms, atnum, xyz, sh, evecs, &
                                      nshell, shell_beg, shell_end, shell_atms, tol, best)
    integer,             intent(in)    :: natoms
    integer,             intent(in)    :: atnum(natoms)
    real(sym_wp),        intent(in)    :: xyz(3, natoms)
    type(atom_shells_t), intent(in)    :: sh
    real(sym_wp),        intent(in)    :: evecs(3,3)
    integer,             intent(in)    :: nshell, shell_beg(3), shell_end(3), shell_atms(:)
    real(sym_wp),        intent(in)    :: tol
    type(cand_group_t),  intent(inout) :: best

    integer, parameter :: MAX_AX = 64
    real(sym_wp) :: c5_ax(3, MAX_AX), c4_ax(3, MAX_AX), c3_ax(3, MAX_AX)
    integer :: nc5, nc4, nc3
    integer :: s, i, j, k, m, a0, a1, n_anc, anc(2), i1, i2, ib, ic
    real(sym_wp) :: u(3), d1, d2, best_dot, dt, tol_d
    real(sym_wp), allocatable :: dists(:)
    integer,      allocatable :: ord(:)
    real(sym_wp) :: F(3,3), F_tmp(3,3), a_vec(3), b_vec(3), ex(3), ey(3), ez(3), u3(3), dp
    real(sym_wp) :: R_c3(3,3)
    type(cand_group_t) :: cand

    nc5 = 0; nc4 = 0; nc3 = 0
    tol_d = 2.5d0 * tol + 1.0d-8

    ! Test the 3 inertia axes first
    do k = 1, 3
      call probe_polyhedral_axis(natoms, atnum, xyz, sh, evecs(:, k), tol, &
                                 c5_ax, nc5, c4_ax, nc4, c3_ax, nc3)
    end do

    ! Test atom vectors and 2-anchor equal-distance triangle normals on minimal shells
    do s = 1, nshell
      m = shell_end(s) - shell_beg(s) + 1
      if (m < 2) cycle

      ! (a) Atom unit vectors (finds axes passing through vertices, e.g. CH4 C3, SF6 C4)
      do k = shell_beg(s), shell_end(s)
        i = shell_atms(k)
        u = xyz(:, i) / max(norm2(xyz(:, i)), 1.0d-15)
        call probe_polyhedral_axis(natoms, atnum, xyz, sh, u, tol, &
                                   c5_ax, nc5, c4_ax, nc4, c3_ax, nc3)
      end do

      if (m < 3) cycle

      ! (b) Pick up to 2 near-orthogonal anchors in shell s
      a0 = shell_atms(shell_beg(s))
      anc(1) = a0
      n_anc = 1
      best_dot = 2.0d0
      a1 = 0
      u = xyz(:, a0) / max(norm2(xyz(:, a0)), 1.0d-15)
      do k = shell_beg(s) + 1, shell_end(s)
        j = shell_atms(k)
        dt = abs(dot_product(u, xyz(:, j) / max(norm2(xyz(:, j)), 1.0d-15)))
        if (dt < best_dot) then
          best_dot = dt
          a1 = j
        end if
      end do
      if (a1 > 0 .and. best_dot < 0.99d0) then
        n_anc = 2
        anc(2) = a1
      end if

      allocate(dists(m), ord(m))
      do k = 1, n_anc
        a0 = anc(k)
        j = 0
        do i = shell_beg(s), shell_end(s)
          i1 = shell_atms(i)
          if (i1 == a0) cycle
          j = j + 1
          ord(j) = i1
          dists(j) = norm2(xyz(:, i1) - xyz(:, a0))
        end do
        if (j < 2) cycle
        call quicksort_rad(dists, ord, 1, j)

        ! Pair neighbors at the same distance from anchor a0 (ascending distance)
        do i1 = 1, j - 1
          d1 = dists(i1)
          if (d1 <= tol) cycle
          do i2 = i1 + 1, j
            d2 = dists(i2)
            if (d2 - d1 > tol_d) exit
            ib = ord(i1)
            ic = ord(i2)
            u = cross3(xyz(:, ib) - xyz(:, a0), xyz(:, ic) - xyz(:, a0))
            if (norm2(u) <= tol * d1) cycle
            u = u / norm2(u)
            call probe_polyhedral_axis(natoms, atnum, xyz, sh, u, tol, &
                                       c5_ax, nc5, c4_ax, nc4, c3_ax, nc3)
            if (nc5 >= 2) exit
          end do
          if (nc5 >= 2) exit
        end do
        if (nc5 >= 2) exit
      end do
      deallocate(dists, ord)
      if (nc5 >= 2) exit
    end do

    !--- Check Icosahedral groups (Ih = 120, I = 60) ---
    if (nc5 >= 2) then
      do i = 1, nc5 - 1
        do j = i + 1, nc5
          a_vec = c5_ax(:, i)
          b_vec = c5_ax(:, j)
          dp = dot_product(a_vec, b_vec)
          if (dp < 0.0d0) then
            b_vec = -b_vec
            dp = -dp
          end if
          ! Angle between adjacent C5 axes has cos(theta) = 1/sqrt(5) ~= 0.4472136
          if (abs(dp - 1.0d0 / sqrt(5.0d0)) > 0.15d0) cycle
          ez = a_vec + b_vec
          ey = a_vec - b_vec
          if (norm2(ez) < 1.0d-6 .or. norm2(ey) < 1.0d-6) cycle
          ez = ez / norm2(ez)
          ey = ey / norm2(ey)
          ex = cross3(ey, ez)
          ex = ex / max(norm2(ex), 1.0d-15)
          F_tmp(:, 1) = ex; F_tmp(:, 2) = ey; F_tmp(:, 3) = ez
          call ortho_polar3x3(F_tmp, F)

          call refine_polyhedral_frame(PG_FAM_I, F, natoms, atnum, xyz, sh, tol)
          call try_verify_group(PG_FAM_IH, 5, F, natoms, atnum, xyz, sh, tol, cand)
          call update_best_candidate(cand, best)
          if (best%order == 120) return
          call try_verify_group(PG_FAM_I, 5, F, natoms, atnum, xyz, sh, tol, cand)
          call update_best_candidate(cand, best)
          if (best%order == 60) return
        end do
      end do
    end if

    !--- Check Octahedral groups (Oh = 48, O = 24) from C4 axes ---
    if (nc4 >= 2) then
      do i = 1, nc4 - 1
        do j = i + 1, nc4
          a_vec = c4_ax(:, i)
          b_vec = c4_ax(:, j)
          if (abs(dot_product(a_vec, b_vec)) > 0.15d0) cycle
          call build_frame_from_zx(a_vec, b_vec, F)
          call refine_polyhedral_frame(PG_FAM_O, F, natoms, atnum, xyz, sh, tol)
          call try_verify_group(PG_FAM_OH, 4, F, natoms, atnum, xyz, sh, tol, cand)
          call update_best_candidate(cand, best)
          if (best%order == 48) return
          call try_verify_group(PG_FAM_O, 4, F, natoms, atnum, xyz, sh, tol, cand)
          call update_best_candidate(cand, best)
          if (best%order == 24) return
        end do
      end do
    end if

    !--- Check Cubic/Tetrahedral groups (Oh, O, Td, Th, T) from C3 axes ---
    if (nc3 >= 2) then
      do i = 1, nc3 - 1
        do j = i + 1, nc3
          a_vec = c3_ax(:, i)
          b_vec = c3_ax(:, j)
          dp = dot_product(a_vec, b_vec)
          if (dp < 0.0d0) then
            b_vec = -b_vec
            dp = -dp
          end if
          ! Angle between tetrahedral C3 axes has cos(theta) = 1/3 ~= 0.333333
          if (abs(dp - 1.0d0 / 3.0d0) > 0.15d0) cycle
          ! Construct the 3 orthogonal cubic C2 axes directly from a_vec and b_vec
          ex = a_vec - b_vec
          if (norm2(ex) < 1.0d-6) cycle
          ex = ex / norm2(ex)
          R_c3 = sym_rotmat_axis(a_vec, TWOPI / 3.0d0)
          u3 = matmul(R_c3, b_vec)
          ey = a_vec - u3
          if (norm2(ey) < 1.0d-6) cycle
          ey = ey / norm2(ey)
          ez = cross3(ex, ey)
          if (norm2(ez) < 1.0d-6) cycle
          ez = ez / norm2(ez)
          F_tmp(:, 1) = ex; F_tmp(:, 2) = ey; F_tmp(:, 3) = ez
          call ortho_polar3x3(F_tmp, F)

          call refine_polyhedral_frame(PG_FAM_T, F, natoms, atnum, xyz, sh, tol)

          ! Test Oh -> O -> Td -> Th -> T
          call try_verify_group(PG_FAM_OH, 4, F, natoms, atnum, xyz, sh, tol, cand)
          call update_best_candidate(cand, best)
          if (best%order == 48) return

          call try_verify_group(PG_FAM_O, 4, F, natoms, atnum, xyz, sh, tol, cand)
          call update_best_candidate(cand, best)

          call try_verify_group(PG_FAM_TD, 3, F, natoms, atnum, xyz, sh, tol, cand)
          call update_best_candidate(cand, best)

          call try_verify_group(PG_FAM_TH, 3, F, natoms, atnum, xyz, sh, tol, cand)
          call update_best_candidate(cand, best)

          if (best%order >= 24) return

          call try_verify_group(PG_FAM_T, 3, F, natoms, atnum, xyz, sh, tol, cand)
          call update_best_candidate(cand, best)
          if (best%order == 12) return
        end do
      end do
    end if
  end subroutine search_polyhedral_groups

  ! Helper: test if unit vector u is a C5, C4, or C3 axis and store distinct refined axes
  subroutine probe_polyhedral_axis(natoms, atnum, xyz, sh, u_in, tol, &
                                   c5_ax, nc5, c4_ax, nc4, c3_ax, nc3)
    integer,             intent(in)    :: natoms
    integer,             intent(in)    :: atnum(natoms)
    real(sym_wp),        intent(in)    :: xyz(3, natoms)
    type(atom_shells_t), intent(in)    :: sh
    real(sym_wp),        intent(in)    :: u_in(3), tol
    real(sym_wp),        intent(inout) :: c5_ax(:,:), c4_ax(:,:), c3_ax(:,:)
    integer,             intent(inout) :: nc5, nc4, nc3

    integer, parameter :: orders(3) = (/ 5, 4, 3 /)
    integer :: idx, ord
    real(sym_wp) :: u(3), u_ref(3), R(3,3), err_try
    integer, allocatable :: perm(:)
    logical :: ok

    u = u_in / max(norm2(u_in), 1.0d-15)
    allocate(perm(natoms))
    do idx = 1, 3
      ord = orders(idx)
      if (ord == 5 .and. axis_in_list(u, c5_ax, nc5, 0.995d0)) cycle
      if (ord == 4 .and. axis_in_list(u, c4_ax, nc4, 0.995d0)) cycle
      if (ord == 3 .and. axis_in_list(u, c3_ax, nc3, 0.995d0)) cycle

      R = sym_rotmat_axis(u, TWOPI / real(ord, sym_wp))
      call check_op_coord(natoms, atnum, xyz, sh, R, tol, ok, perm, err_try)
      if (ok) then
        call refine_cn_axis(natoms, xyz, perm, u, u_ref)
        if (ord == 5) then
          call append_unique_axis(u_ref, c5_ax, nc5, 0.99d0)
        else if (ord == 4) then
          call append_unique_axis(u_ref, c4_ax, nc4, 0.99d0)
        else
          call append_unique_axis(u_ref, c3_ax, nc3, 0.99d0)
        end if
      end if
    end do
    deallocate(perm)
  end subroutine probe_polyhedral_axis

  ! Refine the 3 orthogonal C2 axes of a cubic (T/O) or icosahedral (I) frame
  ! simultaneously via exact LSQ C2 refinement + symmetric polar orthogonalization.
  subroutine refine_polyhedral_frame(base_fam, F, natoms, atnum, xyz, sh, tol)
    integer,             intent(in)    :: base_fam, natoms
    real(sym_wp),        intent(inout) :: F(3,3)
    integer,             intent(in)    :: atnum(natoms)
    real(sym_wp),        intent(in)    :: xyz(3, natoms)
    type(atom_shells_t), intent(in)    :: sh
    real(sym_wp),        intent(in)    :: tol

    real(sym_wp) :: F_raw(3,3), R(3,3), u_ref(3), err_try
    integer :: k, n_ok
    integer, allocatable :: perm(:)
    logical :: ok

    allocate(perm(natoms))
    F_raw = F
    n_ok = 0
    do k = 1, 3
      if (base_fam == PG_FAM_O) then
        R = sym_rotmat_axis(F(:, k), 0.5d0 * PI)
        call check_op_coord(natoms, atnum, xyz, sh, R, tol, ok, perm, err_try)
        if (ok) then
          call refine_cn_axis(natoms, xyz, perm, F(:, k), u_ref)
          F_raw(:, k) = u_ref
          n_ok = n_ok + 1
          cycle
        end if
      end if
      R = sym_rotmat_axis(F(:, k), PI)
      call check_op_coord(natoms, atnum, xyz, sh, R, tol, ok, perm, err_try)
      if (ok) then
        call refine_c2_axis(natoms, xyz, perm, F(:, k), u_ref)
        F_raw(:, k) = u_ref
        n_ok = n_ok + 1
      end if
    end do
    deallocate(perm)

    if (n_ok == 3) then
      call ortho_polar3x3(F_raw, F)
    end if
  end subroutine refine_polyhedral_frame

  pure logical function axis_in_list(u, ax_list, n_ax, cos_thr)
    real(sym_wp), intent(in) :: u(3), ax_list(:,:), cos_thr
    integer,      intent(in) :: n_ax
    integer :: k
    axis_in_list = .false.
    do k = 1, n_ax
      if (abs(dot_product(u, ax_list(:, k))) >= cos_thr) then
        axis_in_list = .true.
        return
      end if
    end do
  end function axis_in_list

  subroutine append_unique_axis(u, ax_list, n_ax, cos_thr)
    real(sym_wp), intent(in)    :: u(3), cos_thr
    real(sym_wp), intent(inout) :: ax_list(:,:)
    integer,      intent(inout) :: n_ax

    real(sym_wp) :: un(3), nrm
    nrm = norm2(u)
    if (nrm < 1.0d-12) return
    un = u / nrm
    if (axis_in_list(un, ax_list, n_ax, cos_thr)) return
    if (n_ax < size(ax_list, 2)) then
      n_ax = n_ax + 1
      ax_list(:, n_ax) = un
    end if
  end subroutine append_unique_axis

  !-----------------------------------------------------------------------------
  ! Search all axial (Cn, S2n, Cnh, Cnv, Dn, Dnh, Dnd for ANY n >= 2) and
  ! low-symmetry (Cs, Ci, C1) groups, including accidental symmetric/spherical
  ! tops.
  !-----------------------------------------------------------------------------
  subroutine search_axial_and_low_groups(natoms, atnum, xyz, sh, evecs, &
                                         is_sph, is_symtop, nshell, shell_beg, &
                                         shell_end, shell_atms, tol, best)
    integer,             intent(in)    :: natoms
    integer,             intent(in)    :: atnum(natoms)
    real(sym_wp),        intent(in)    :: xyz(3, natoms)
    type(atom_shells_t), intent(in)    :: sh
    real(sym_wp),        intent(in)    :: evecs(3,3)
    logical,             intent(in)    :: is_sph, is_symtop
    integer,             intent(in)    :: nshell, shell_beg(3), shell_end(3), shell_atms(:)
    real(sym_wp),        intent(in)    :: tol
    type(cand_group_t),  intent(inout) :: best

    integer, parameter :: MAX_CAND_AX = 512
    real(sym_wp), parameter :: COS_CAND_DEDUP = 1.0d0 - 1.0d-8
    real(sym_wp) :: cand_ax(3, MAX_CAND_AX), valid_c2(3, MAX_CAND_AX)
    integer :: n_cand_ax, n_c2, max_n, n_ord
    real(sym_wp) :: best_cn_axis(3), best_cn_err, u_ref(3), err_cn, u(3), v(3)
    real(sym_wp) :: F(3,3), R_test(3,3), err_try, n_ref(3), n_best_sig(3), err_best_sig
    real(sym_wp) :: d1, d2, tol_d
    integer :: s, i, j, k, m, i1, i2, a0, ib, ic
    integer, allocatable :: perm(:), ord(:)
    real(sym_wp), allocatable :: dists(:)
    logical :: ok, found_inv, found_sig
    type(cand_group_t) :: cand

    n_cand_ax = 0
    ! Always include the 3 inertia principal axes
    do k = 1, 3
      call append_unique_axis(evecs(:, k), cand_ax, n_cand_ax, COS_CAND_DEDUP)
    end do

    ! For spherical or symmetric tops (which could be accidental tops with axes
    ! inside a degenerate inertia subspace), add candidate axes from minimal shells.
    ! Use tight COS_CAND_DEDUP so true shell axes are never merged into arbitrary
    ! degenerate inertia eigenvectors!
    if (is_sph .or. is_symtop) then
      tol_d = 2.5d0 * tol + 1.0d-8
      do s = 1, nshell
        m = shell_end(s) - shell_beg(s) + 1
        ! Atom vectors (axes passing through atoms)
        do k = shell_beg(s), shell_end(s)
          i = shell_atms(k)
          call append_unique_axis(xyz(:, i), cand_ax, n_cand_ax, COS_CAND_DEDUP)
        end do
        ! Pair midpoints (C2 axes bisecting atom pairs) and shell plane normals:
        ! for small shells test all pairs; for large shells test anchor pairs O(m).
        if (m >= 2) then
          if (m <= 32) then
            do i = shell_beg(s), shell_end(s) - 1
              do j = i + 1, shell_end(s)
                v = xyz(:, shell_atms(i)) + xyz(:, shell_atms(j))
                if (norm2(v) > tol) call append_unique_axis(v, cand_ax, n_cand_ax, COS_CAND_DEDUP)
                u = cross3(xyz(:, shell_atms(i)), xyz(:, shell_atms(j)))
                if (norm2(u) > tol * sh%rad(shell_atms(i))) &
                  call append_unique_axis(u, cand_ax, n_cand_ax, COS_CAND_DEDUP)
              end do
            end do
          else
            a0 = shell_atms(shell_beg(s))
            do j = shell_beg(s) + 1, shell_end(s)
              v = xyz(:, a0) + xyz(:, shell_atms(j))
              if (norm2(v) > tol) call append_unique_axis(v, cand_ax, n_cand_ax, COS_CAND_DEDUP)
            end do
          end if
        end if
        ! Equal-distance anchor triangles (for accidental spherical tops with C_n, n >= 3)
        if (is_sph .and. m >= 3) then
          a0 = shell_atms(shell_beg(s))
          allocate(dists(m), ord(m))
          j = 0
          do i = shell_beg(s), shell_end(s)
            i1 = shell_atms(i)
            if (i1 == a0) cycle
            j = j + 1
            ord(j) = i1
            dists(j) = norm2(xyz(:, i1) - xyz(:, a0))
          end do
          if (j >= 2) then
            call quicksort_rad(dists, ord, 1, j)
            do i1 = 1, j - 1
              d1 = dists(i1)
              if (d1 <= tol) cycle
              do i2 = i1 + 1, j
                d2 = dists(i2)
                if (d2 - d1 > tol_d) exit
                ib = ord(i1); ic = ord(i2)
                u = cross3(xyz(:, ib) - xyz(:, a0), xyz(:, ic) - xyz(:, a0))
                if (norm2(u) > tol * d1) call append_unique_axis(u, cand_ax, n_cand_ax, COS_CAND_DEDUP)
              end do
            end do
          end if
          deallocate(dists, ord)
        end if
      end do
    end if

    ! Probe every candidate axis for its highest proper rotation order
    max_n = 1
    best_cn_axis = evecs(:, 3)
    best_cn_err = 1.0d30
    n_c2 = 0

    do k = 1, n_cand_ax
      call find_highest_cn_on_axis(natoms, atnum, xyz, sh, cand_ax(:, k), tol, &
                                   n_ord, u_ref, err_cn)
      if (n_ord >= 3) then
        if (n_ord > max_n .or. (n_ord == max_n .and. err_cn < best_cn_err)) then
          max_n = n_ord
          best_cn_axis = u_ref
          best_cn_err = err_cn
        end if
      else if (n_ord == 2) then
        call append_unique_axis(u_ref, valid_c2, n_c2, 0.99d0)
      end if
    end do

    !--- Case A: Unique principal axis of order n >= 3 ---
    if (max_n >= 3) then
      call classify_axial_axis(max_n, best_cn_axis, natoms, atnum, xyz, sh, tol, best)
      return
    end if

    !--- Case B: Highest proper rotation order is n = 2 ---
    if (n_c2 >= 1) then
      do k = 1, n_c2
        call classify_axial_axis(2, valid_c2(:, k), natoms, atnum, xyz, sh, tol, best)
      end do
      return
    end if

    !--- Case C: No proper rotation axis -> test Ci, Cs, C1 ---
    allocate(perm(natoms))
    R_test = -eye3()
    call check_op_coord(natoms, atnum, xyz, sh, R_test, tol, found_inv, perm, err_try)
    if (found_inv) then
      call try_verify_group(PG_FAM_CI, 1, evecs, natoms, atnum, xyz, sh, tol, cand)
      call update_best_candidate(cand, best)
    end if

    ! Search mirror planes from inertia eigenvectors + pair differences in minimal shells
    found_sig = .false.
    err_best_sig = 1.0d30
    n_best_sig = 0.0d0

    do k = 1, 3
      R_test = sym_reflmat_normal(evecs(:, k))
      call check_op_coord(natoms, atnum, xyz, sh, R_test, tol, ok, perm, err_try)
      if (ok) then
        call refine_sigma_normal(natoms, xyz, perm, evecs(:, k), n_ref)
        R_test = sym_reflmat_normal(n_ref)
        call check_op_coord(natoms, atnum, xyz, sh, R_test, tol, ok, perm, err_try)
        if (ok .and. err_try < err_best_sig) then
          found_sig = .true.
          n_best_sig = n_ref
          err_best_sig = err_try
        end if
      end if
    end do

    if (.not. found_sig .and. (is_sph .or. is_symtop)) then
      do s = 1, nshell
        m = shell_end(s) - shell_beg(s) + 1
        if (m < 2) cycle
        do i = shell_beg(s), shell_end(s) - 1
          do j = i + 1, shell_end(s)
            v = xyz(:, shell_atms(i)) - xyz(:, shell_atms(j))
            if (norm2(v) <= tol) cycle
            v = v / norm2(v)
            R_test = sym_reflmat_normal(v)
            call check_op_coord(natoms, atnum, xyz, sh, R_test, tol, ok, perm, err_try)
            if (ok) then
              call refine_sigma_normal(natoms, xyz, perm, v, n_ref)
              R_test = sym_reflmat_normal(n_ref)
              call check_op_coord(natoms, atnum, xyz, sh, R_test, tol, ok, perm, err_try)
              if (ok .and. err_try < err_best_sig) then
                found_sig = .true.
                n_best_sig = n_ref
                err_best_sig = err_try
              end if
            end if
          end do
        end do
      end do
    end if

    if (found_sig) then
      call build_frame_from_z(n_best_sig, F)
      call try_verify_group(PG_FAM_CS, 1, F, natoms, atnum, xyz, sh, tol, cand)
      call update_best_candidate(cand, best)
      ! If BOTH i and sigma passed on a noise boundary, also check C2h = <sigma, i>
      if (found_inv) then
        call try_verify_group(PG_FAM_CNH, 2, F, natoms, atnum, xyz, sh, tol, cand)
        call update_best_candidate(cand, best)
      end if
    end if

    deallocate(perm)
  end subroutine search_axial_and_low_groups

  !-----------------------------------------------------------------------------
  ! Given a verified principal axis u_z of order n >= 2, test all axial point
  ! groups built on u_z (Dnh, Dnd, Dn, Cnh, Cnv, S2n, Cn) with exact canonical
  ! frame alignment and full closed-group verification.
  !-----------------------------------------------------------------------------
  subroutine classify_axial_axis(n_ord, u_z_in, natoms, atnum, xyz, sh, tol, best)
    integer,             intent(in)    :: n_ord, natoms
    real(sym_wp),        intent(in)    :: u_z_in(3), xyz(3, natoms), tol
    integer,             intent(in)    :: atnum(natoms)
    type(atom_shells_t), intent(in)    :: sh
    type(cand_group_t),  intent(inout) :: best

    real(sym_wp) :: u_z(3), u_x(3), n_sv(3), F(3,3), R_test(3,3), err_try, err_c2, err_sv
    real(sym_wp) :: u_s2n(3), rot_half(3,3)
    logical :: has_sh, has_c2, has_sv, has_s2n
    integer, allocatable :: perm(:)
    type(cand_group_t) :: cand

    u_z = u_z_in / max(norm2(u_z_in), 1.0d-15)
    allocate(perm(natoms))

    ! Check horizontal mirror plane sigma_h perpendicular to u_z
    R_test = sym_reflmat_normal(u_z)
    call check_op_coord(natoms, atnum, xyz, sh, R_test, tol, has_sh, perm, err_try)

    ! Check improper rotation S_{2n} about u_z
    R_test = sym_improtmat_axis(u_z, PI / real(n_ord, sym_wp))
    call check_op_coord(natoms, atnum, xyz, sh, R_test, tol, has_s2n, perm, err_try)
    if (has_s2n) then
      call refine_s2n_axis(natoms, xyz, perm, u_z, u_s2n)
    else
      u_s2n = u_z
    end if

    ! Check perpendicular C2 axis and vertical mirror plane
    call find_perp_c2(natoms, atnum, xyz, sh, u_z, tol, has_c2, u_x, err_c2)
    call find_vertical_sigma(natoms, atnum, xyz, sh, u_z, tol, has_sv, n_sv, err_sv)

    ! Test highest-order candidates first and let update_best_candidate keep the
    ! highest verified closed group.

    ! 1. Dnh (order 4n)
    if (has_c2 .and. has_sh) then
      call build_frame_from_zx(u_z, u_x, F)
      call canonicalize_axial_frame(PG_FAM_DNH, n_ord, .false., natoms, atnum, xyz, tol, F)
      call try_verify_group(PG_FAM_DNH, n_ord, F, natoms, atnum, xyz, sh, tol, cand)
      call update_best_candidate(cand, best)
    end if

    ! 2. Dnd (order 4n): can be seeded from perp C2 or from vertical sigma_d + S_{2n}
    if (has_c2 .and. (has_sv .or. has_s2n)) then
      call build_frame_from_zx(u_z, u_x, F)
      call try_verify_group(PG_FAM_DND, n_ord, F, natoms, atnum, xyz, sh, tol, cand)
      call update_best_candidate(cand, best)
    else if (has_sv .and. has_s2n) then
      ! In Dnd, C2' is rotated by pi/(2n) from the sigma_d plane vector (u_z x n_sv)
      call build_frame_from_zx(u_s2n, cross3(u_s2n, n_sv), F)
      rot_half = sym_rotmat_axis((/ 0.0d0, 0.0d0, 1.0d0 /), PI / real(2 * n_ord, sym_wp))
      F = matmul(F, rot_half)
      call try_verify_group(PG_FAM_DND, n_ord, F, natoms, atnum, xyz, sh, tol, cand)
      call update_best_candidate(cand, best)
    end if

    ! 3. Dn (order 2n)
    if (has_c2) then
      call build_frame_from_zx(u_z, u_x, F)
      call canonicalize_axial_frame(PG_FAM_DN, n_ord, .false., natoms, atnum, xyz, tol, F)
      call try_verify_group(PG_FAM_DN, n_ord, F, natoms, atnum, xyz, sh, tol, cand)
      call update_best_candidate(cand, best)
    end if

    ! 4. Cnh (order 2n)
    if (has_sh) then
      call build_frame_from_z(u_z, F)
      call try_verify_group(PG_FAM_CNH, n_ord, F, natoms, atnum, xyz, sh, tol, cand)
      call update_best_candidate(cand, best)
    end if

    ! 5. Cnv (order 2n): e_x lies IN a sigma_v plane (so e_y = n_sv)
    if (has_sv) then
      call build_frame_from_zx(u_z, cross3(n_sv, u_z), F)
      call canonicalize_axial_frame(PG_FAM_CNV, n_ord, .false., natoms, atnum, xyz, tol, F)
      call try_verify_group(PG_FAM_CNV, n_ord, F, natoms, atnum, xyz, sh, tol, cand)
      call update_best_candidate(cand, best)
    end if

    ! 6. S2n (order 2n)
    if (has_s2n) then
      call build_frame_from_z(u_s2n, F)
      call try_verify_group(PG_FAM_S2N, n_ord, F, natoms, atnum, xyz, sh, tol, cand)
      call update_best_candidate(cand, best)
    end if

    ! 7. Cn (order n)
    call build_frame_from_z(u_z, F)
    call try_verify_group(PG_FAM_CN, n_ord, F, natoms, atnum, xyz, sh, tol, cand)
    call update_best_candidate(cand, best)

    deallocate(perm)
  end subroutine classify_axial_axis

  !-----------------------------------------------------------------------------
  ! Enforce Mulliken (1955) canonical standard orientation for axial groups
  ! where axis assignment affects irrep labels (C2v, D2, D2h, even-n Cnv/Dn/Dnh).
  !-----------------------------------------------------------------------------
  subroutine canonicalize_axial_frame(family, n_ord, is_planar, natoms, atnum, xyz, tol, F)
    integer,      intent(in)    :: family, n_ord, natoms, atnum(natoms)
    logical,      intent(in)    :: is_planar
    real(sym_wp), intent(in)    :: xyz(3, natoms), tol
    real(sym_wp), intent(inout) :: F(3,3)

    real(sym_wp) :: rot(3,3), F_alt(3,3), r_loc(3), r_sum(3), I_ax(3)
    integer :: i, k, cnt(3), zsum(3), pcnt(2), pzsum(2), acnt(2), azsum(2)
    integer :: ord(3), tmp_i, c1, c2, p1, p2
    real(sym_wp) :: angle, d_ax, d_pl, ca, sa, x_p, y_p

    !--- C2v: Mulliken convention puts molecular plane (or plane with most atoms) = yz ---
    if (family == PG_FAM_CNV .and. n_ord == 2) then
      ! Current F has sigma_v(xz) (y = 0) and sigma_v'(yz) (x = 0)
      pcnt = 0; pzsum = 0; r_sum = 0.0d0
      do i = 1, natoms
        r_loc = matmul(transpose(F), xyz(:, i))
        if (abs(r_loc(2)) <= tol) then
          pcnt(1) = pcnt(1) + 1           ! in xz plane
          pzsum(1) = pzsum(1) + abs(atnum(i))
          r_sum(1) = r_sum(1) + r_loc(1)**2
        end if
        if (abs(r_loc(1)) <= tol) then
          pcnt(2) = pcnt(2) + 1           ! in yz plane
          pzsum(2) = pzsum(2) + abs(atnum(i))
          r_sum(2) = r_sum(2) + r_loc(2)**2
        end if
      end do
      ! Swap x and y (rotate by 90 deg about z) if xz has strictly more atoms than yz
      if (pcnt(1) > pcnt(2) .or. &
          (pcnt(1) == pcnt(2) .and. pzsum(1) > pzsum(2)) .or. &
          (pcnt(1) == pcnt(2) .and. pzsum(1) == pzsum(2) .and. r_sum(1) > r_sum(2) + 1.0d-6)) then
        rot = sym_rotmat_axis((/ 0.0d0, 0.0d0, 1.0d0 /), 0.5d0 * PI)
        F = matmul(F, rot)
      end if
      return
    end if

    !--- D2 and D2h: Mulliken (1955) convention ---
    ! Planar D2h: x perpendicular to molecular plane (yz = mol plane), z = in-plane
    !   axis passing through most atoms (tie-break: smaller moment of inertia I).
    ! Non-planar D2 / D2h: z = axis with most atoms (tie-break: smallest I),
    !   then y, then x (I_z <= I_y <= I_x when atom counts tie).
    if ((family == PG_FAM_DNH .or. family == PG_FAM_DN) .and. n_ord == 2) then
      cnt = 0; zsum = 0; I_ax = 0.0d0
      do i = 1, natoms
        r_loc = matmul(transpose(F), xyz(:, i))
        ! Distance to x, y, z axes
        if (hypot(r_loc(2), r_loc(3)) <= tol) then
          cnt(1) = cnt(1) + 1; zsum(1) = zsum(1) + abs(atnum(i))
        end if
        if (hypot(r_loc(1), r_loc(3)) <= tol) then
          cnt(2) = cnt(2) + 1; zsum(2) = zsum(2) + abs(atnum(i))
        end if
        if (hypot(r_loc(1), r_loc(2)) <= tol) then
          cnt(3) = cnt(3) + 1; zsum(3) = zsum(3) + abs(atnum(i))
        end if
        I_ax(1) = I_ax(1) + r_loc(2)**2 + r_loc(3)**2
        I_ax(2) = I_ax(2) + r_loc(1)**2 + r_loc(3)**2
        I_ax(3) = I_ax(3) + r_loc(1)**2 + r_loc(2)**2
      end do

      if (is_planar .and. family == PG_FAM_DNH) then
        ! F(:,3) is currently the molecular plane normal -> make it new x-axis!
        ! Choose between F(:,1) and F(:,2) for new z-axis.
        if (cnt(1) > cnt(2) .or. &
            (cnt(1) == cnt(2) .and. zsum(1) > zsum(2)) .or. &
            (cnt(1) == cnt(2) .and. zsum(1) == zsum(2) .and. I_ax(1) < I_ax(2) - 1.0d-6)) then
          F_alt(:, 1) = F(:, 3)
          F_alt(:, 2) = F(:, 2)
          F_alt(:, 3) = F(:, 1)
        else
          F_alt(:, 1) = F(:, 3)
          F_alt(:, 2) = F(:, 1)
          F_alt(:, 3) = F(:, 2)
        end if
        if (det3(F_alt) < 0.0d0) F_alt(:, 2) = -F_alt(:, 2)
        F = F_alt
      else
        ! Rank axes for (z, y, x): prefer larger cnt, larger zsum, smaller I_ax
        ord = (/ 1, 2, 3 /)
        do i = 1, 2
          do k = i + 1, 3
            c1 = ord(i); c2 = ord(k)
            if (cnt(c2) > cnt(c1) .or. &
                (cnt(c2) == cnt(c1) .and. zsum(c2) > zsum(c1)) .or. &
                (cnt(c2) == cnt(c1) .and. zsum(c2) == zsum(c1) .and. I_ax(c2) < I_ax(c1) - 1.0d-6)) then
              tmp_i = ord(i); ord(i) = ord(k); ord(k) = tmp_i
            end if
          end do
        end do
        ! ord(1) -> z, ord(2) -> y, ord(3) -> x
        F_alt(:, 3) = F(:, ord(1))
        F_alt(:, 2) = F(:, ord(2))
        F_alt(:, 1) = F(:, ord(3))
        if (det3(F_alt) < 0.0d0) F_alt(:, 1) = -F_alt(:, 1)
        F = F_alt
      end if
      return
    end if

    !--- Even n >= 4 in Cnv, Dn, Dnh: distinguish Class A (angle 0) vs Class B (angle pi/n) ---
    ! Mulliken convention: C2' (for Dn/Dnh) or sigma_v (for Cnv) contains MORE atoms.
    if (n_ord >= 4 .and. mod(n_ord, 2) == 0 .and. &
        (family == PG_FAM_CNV .or. family == PG_FAM_DN .or. family == PG_FAM_DNH)) then
      acnt = 0; azsum = 0; pcnt = 0; pzsum = 0
      do k = 0, n_ord - 1
        angle = real(k, sym_wp) * PI / real(n_ord, sym_wp)
        ca = cos(angle); sa = sin(angle)
        p1 = mod(k, 2) + 1  ! 1 = Class A (even k, contains e_x), 2 = Class B (odd k)
        do i = 1, natoms
          r_loc = matmul(transpose(F), xyz(:, i))
          ! Coordinate perpendicular to line at angle in xy plane
          x_p =  ca * r_loc(1) + sa * r_loc(2)
          y_p = -sa * r_loc(1) + ca * r_loc(2)
          d_ax = hypot(y_p, r_loc(3))
          d_pl = abs(y_p)
          if (d_ax <= tol) then
            acnt(p1) = acnt(p1) + 1
            azsum(p1) = azsum(p1) + abs(atnum(i))
          end if
          if (d_pl <= tol) then
            pcnt(p1) = pcnt(p1) + 1
            pzsum(p1) = pzsum(p1) + abs(atnum(i))
          end if
        end do
      end do

      p2 = 0
      if (family == PG_FAM_CNV) then
        if (pcnt(2) > pcnt(1) .or. (pcnt(2) == pcnt(1) .and. pzsum(2) > pzsum(1))) p2 = 1
      else
        if (acnt(2) > acnt(1)) then
          p2 = 1
        else if (acnt(2) == acnt(1) .and. family == PG_FAM_DNH .and. pcnt(2) /= pcnt(1)) then
          if (pcnt(2) > pcnt(1)) p2 = 1
        else if (acnt(2) == acnt(1) .and. azsum(2) > azsum(1)) then
          p2 = 1
        else if (acnt(2) == acnt(1) .and. azsum(2) == azsum(1) .and. &
                 family == PG_FAM_DNH .and. pzsum(2) > pzsum(1)) then
          p2 = 1
        end if
      end if

      if (p2 == 1) then
        rot = sym_rotmat_axis((/ 0.0d0, 0.0d0, 1.0d0 /), PI / real(n_ord, sym_wp))
        F = matmul(F, rot)
      end if
    end if
  end subroutine canonicalize_axial_frame

!===============================================================================
! SECTION 5: EXACT GROUP GENERATION, VERIFICATION & ANALYTICAL CHARACTER TABLES
!===============================================================================

  ! Format canonical Schoenflies point-group label into character(len=5)
  subroutine format_pg_label(family, n_ord, label)
    integer,          intent(in)  :: family, n_ord
    character(len=5), intent(out) :: label

    character(len=16) :: buf
    label = '     '

    select case (family)
    case (PG_FAM_C1);    buf = 'C1'
    case (PG_FAM_CS);    buf = 'Cs'
    case (PG_FAM_CI);    buf = 'Ci'
    case (PG_FAM_CN);    write(buf, '("C",i0)') n_ord
    case (PG_FAM_S2N);   write(buf, '("S",i0)') 2 * n_ord
    case (PG_FAM_CNH);   write(buf, '("C",i0,"h")') n_ord
    case (PG_FAM_CNV);   write(buf, '("C",i0,"v")') n_ord
    case (PG_FAM_DN);    write(buf, '("D",i0)') n_ord
    case (PG_FAM_DNH);   write(buf, '("D",i0,"h")') n_ord
    case (PG_FAM_DND);   write(buf, '("D",i0,"d")') n_ord
    case (PG_FAM_T);     buf = 'T'
    case (PG_FAM_TH);    buf = 'Th'
    case (PG_FAM_TD);    buf = 'Td'
    case (PG_FAM_O);     buf = 'O'
    case (PG_FAM_OH);    buf = 'Oh'
    case (PG_FAM_I);     buf = 'I'
    case (PG_FAM_IH);    buf = 'Ih'
    case (PG_FAM_CINFV); buf = 'Cinfv'
    case (PG_FAM_DINFH); buf = 'Dinfh'
    case (PG_FAM_KH);    buf = 'Kh'
    case default;        buf = 'C1'
    end select

    label = trim(adjustl(buf))
  end subroutine format_pg_label

  ! Verify EVERY operation of candidate finite point group (family, n_ord, F)
  ! against the actual atomic coordinates within tol.
  subroutine try_verify_group(family, n_ord, F, natoms, atnum, xyz, sh, tol, cand)
    integer,             intent(in)  :: family, n_ord, natoms
    real(sym_wp),        intent(in)  :: F(3,3), xyz(3, natoms), tol
    integer,             intent(in)  :: atnum(natoms)
    type(atom_shells_t), intent(in)  :: sh
    type(cand_group_t),  intent(out) :: cand

    type(symop_t), allocatable :: ops(:)
    integer :: nops, g
    real(sym_wp) :: R_mol(3,3), err_g, max_err
    integer, allocatable :: perm(:)
    logical :: ok

    cand%valid = .false.
    cand%family = family
    cand%n = n_ord
    cand%axes = F
    cand%max_err = 1.0d30
    cand%order = 0

    call generate_standard_ops(family, n_ord, nops, ops)
    allocate(perm(natoms))
    max_err = 0.0d0

    do g = 1, nops
      R_mol = matmul(matmul(F, ops(g)%R_std), transpose(F))
      call check_op_coord(natoms, atnum, xyz, sh, R_mol, tol, ok, perm, err_g)
      if (.not. ok) then
        deallocate(perm, ops)
        return
      end if
      if (err_g > max_err) max_err = err_g
    end do

    cand%valid = .true.
    cand%order = nops
    cand%max_err = max_err
    deallocate(perm, ops)
  end subroutine try_verify_group

  !-----------------------------------------------------------------------------
  ! Generate the complete, exact, algebraically closed list of symmetry
  ! operations in the canonical standard frame (e_x, e_y, e_z) for any finite
  ! point group (family, n_ord). Every operation's exact matrix R_std, op_kind,
  ! order, power, axis (in std frame), and class_id are set consistently with
  ! build_character_table.
  !-----------------------------------------------------------------------------
  recursive subroutine generate_standard_ops(family, n_ord, nops, ops)
    integer,                    intent(in)  :: family, n_ord
    integer,                    intent(out) :: nops
    type(symop_t), allocatable, intent(out) :: ops(:)

    integer :: k, cid, idx, nhalf, n_base, g, n_c_base
    real(sym_wp) :: angle, ax(3), z_ax(3), R_i(3,3), R_sh(3,3), R_gen(3,3,4)
    type(symop_t), allocatable :: base_ops(:)

    z_ax = (/ 0.0d0, 0.0d0, 1.0d0 /)
    R_i  = -eye3()
    R_sh = sym_reflmat_normal(z_ax)

    select case (family)

    case (PG_FAM_C1)
      nops = 1
      allocate(ops(1))
      call set_op_entry(ops(1), eye3(), SYM_OP_E, 1, 1, z_ax, 1)

    case (PG_FAM_CS)
      nops = 2
      allocate(ops(2))
      call set_op_entry(ops(1), eye3(), SYM_OP_E, 1, 1, z_ax, 1)
      call set_op_entry(ops(2), R_sh, SYM_OP_SIGMA, 1, 1, z_ax, 2)

    case (PG_FAM_CI)
      nops = 2
      allocate(ops(2))
      call set_op_entry(ops(1), eye3(), SYM_OP_E, 1, 1, z_ax, 1)
      call set_op_entry(ops(2), R_i, SYM_OP_I, 2, 1, (/ 0.0d0, 0.0d0, 0.0d0 /), 2)

    case (PG_FAM_CN)
      nops = n_ord
      allocate(ops(nops))
      call set_op_entry(ops(1), eye3(), SYM_OP_E, 1, 1, z_ax, 1)
      idx = 1
      nhalf = n_ord / 2
      do k = 1, (n_ord - 1) / 2
        cid = 1 + k
        idx = idx + 1
        call set_op_entry(ops(idx), sym_rotmat_axis(z_ax, TWOPI*real(k, sym_wp)/real(n_ord, sym_wp)), &
                          SYM_OP_CN, n_ord/gcd_int(n_ord, k), k/gcd_int(n_ord, k), z_ax, cid)
        idx = idx + 1
        call set_op_entry(ops(idx), sym_rotmat_axis(z_ax, -TWOPI*real(k, sym_wp)/real(n_ord, sym_wp)), &
                          SYM_OP_CN, n_ord/gcd_int(n_ord, k), (n_ord-k)/gcd_int(n_ord, k), z_ax, cid)
      end do
      if (mod(n_ord, 2) == 0) then
        idx = idx + 1
        call set_op_entry(ops(idx), sym_rotmat_axis(z_ax, PI), SYM_OP_CN, 2, 1, z_ax, nhalf + 1)
      end if

    case (PG_FAM_S2N)
      nops = 2 * n_ord
      allocate(ops(nops))
      if (mod(n_ord, 2) == 0) then
        ! Cyclic group of order 2n generated by S_{2n} (no i)
        call set_op_entry(ops(1), eye3(), SYM_OP_E, 1, 1, z_ax, 1)
        idx = 1
        do k = 1, n_ord - 1
          cid = 1 + k
          angle = PI * real(k, sym_wp) / real(n_ord, sym_wp)
          if (mod(k, 2) == 1) then
            idx = idx + 1
            call set_op_entry(ops(idx), sym_improtmat_axis(z_ax, angle), &
                              SYM_OP_SN, 2*n_ord/gcd_int(2*n_ord, k), k/gcd_int(2*n_ord, k), z_ax, cid)
            idx = idx + 1
            call set_op_entry(ops(idx), sym_improtmat_axis(z_ax, -angle), &
                              SYM_OP_SN, 2*n_ord/gcd_int(2*n_ord, k), (2*n_ord-k)/gcd_int(2*n_ord, k), z_ax, cid)
          else
            idx = idx + 1
            call set_op_entry(ops(idx), sym_rotmat_axis(z_ax, angle), &
                              SYM_OP_CN, 2*n_ord/gcd_int(2*n_ord, k), k/gcd_int(2*n_ord, k), z_ax, cid)
            idx = idx + 1
            call set_op_entry(ops(idx), sym_rotmat_axis(z_ax, -angle), &
                              SYM_OP_CN, 2*n_ord/gcd_int(2*n_ord, k), (2*n_ord-k)/gcd_int(2*n_ord, k), z_ax, cid)
          end if
        end do
        idx = idx + 1
        call set_op_entry(ops(idx), sym_rotmat_axis(z_ax, PI), SYM_OP_CN, 2, 1, z_ax, n_ord + 1)
      else
        ! Odd n: exact direct product Cn x Ci (classes: Cn classes, then i * Cn classes)
        call generate_standard_ops(PG_FAM_CN, n_ord, n_base, base_ops)
        n_c_base = (n_ord - 1) / 2 + 1
        ops(1:n_base) = base_ops(1:n_base)
        do g = 1, n_base
          call classify_matrix_meta(matmul(R_i, base_ops(g)%R_std), ops(n_base + g), &
                                    base_ops(g)%class_id + n_c_base)
        end do
        deallocate(base_ops)
      end if

    case (PG_FAM_CNH)
      call generate_standard_ops(PG_FAM_CN, n_ord, n_base, base_ops)
      nops = 2 * n_base
      n_c_base = n_ord / 2 + 1
      allocate(ops(nops))
      ops(1:n_base) = base_ops(1:n_base)
      if (mod(n_ord, 2) == 0) then
        ! Even n: direct product Cn x Ci (matches g/u character table!)
        do g = 1, n_base
          call classify_matrix_meta(matmul(R_i, base_ops(g)%R_std), ops(n_base + g), &
                                    base_ops(g)%class_id + n_c_base)
        end do
      else
        ! Odd n: direct product Cn x Cs(sigma_h) (matches '/" character table!)
        do g = 1, n_base
          call classify_matrix_meta(matmul(R_sh, base_ops(g)%R_std), ops(n_base + g), &
                                    base_ops(g)%class_id + n_c_base)
        end do
      end if
      deallocate(base_ops)

    case (PG_FAM_CNV)
      call generate_standard_ops(PG_FAM_CN, n_ord, n_base, base_ops)
      nops = 2 * n_ord
      n_c_base = n_ord / 2 + 1
      allocate(ops(nops))
      ops(1:n_base) = base_ops(1:n_base)
      deallocate(base_ops)
      idx = n_base
      ! Vertical mirror planes: plane k contains axis at angle k*pi/n in xy plane,
      ! so its normal is (-sin(angle), cos(angle), 0).
      ! For k = 0: plane is xz (contains e_x), normal = e_y -> sigma_v (class n_c_base + 1).
      ! For even n: even k -> sigma_v (class n_c_base+1), odd k -> sigma_d (class n_c_base+2).
      ! Note for C2v: k=0 -> xz (normal y, class 3), k=1 -> yz (normal x, class 4).
      do k = 0, n_ord - 1
        angle = real(k, sym_wp) * PI / real(n_ord, sym_wp)
        ax = (/ -sin(angle), cos(angle), 0.0d0 /)
        if (mod(n_ord, 2) == 1) then
          cid = n_c_base + 1
        else
          cid = n_c_base + 1 + mod(k, 2)
        end if
        idx = idx + 1
        call set_op_entry(ops(idx), sym_reflmat_normal(ax), SYM_OP_SIGMA, 1, 1, ax, cid)
      end do

    case (PG_FAM_DN)
      if (n_ord == 2) then
        ! D2: classes E(1), C2z(2), C2y(3), C2x(4)
        nops = 4
        allocate(ops(4))
        call set_op_entry(ops(1), eye3(), SYM_OP_E, 1, 1, z_ax, 1)
        call set_op_entry(ops(2), sym_rotmat_axis((/ 0.0d0, 0.0d0, 1.0d0 /), PI), &
                          SYM_OP_CN, 2, 1, (/ 0.0d0, 0.0d0, 1.0d0 /), 2)
        call set_op_entry(ops(3), sym_rotmat_axis((/ 0.0d0, 1.0d0, 0.0d0 /), PI), &
                          SYM_OP_CN, 2, 1, (/ 0.0d0, 1.0d0, 0.0d0 /), 3)
        call set_op_entry(ops(4), sym_rotmat_axis((/ 1.0d0, 0.0d0, 0.0d0 /), PI), &
                          SYM_OP_CN, 2, 1, (/ 1.0d0, 0.0d0, 0.0d0 /), 4)
      else
        call generate_standard_ops(PG_FAM_CN, n_ord, n_base, base_ops)
        nops = 2 * n_ord
        n_c_base = n_ord / 2 + 1
        allocate(ops(nops))
        ops(1:n_base) = base_ops(1:n_base)
        deallocate(base_ops)
        idx = n_base
        do k = 0, n_ord - 1
          angle = real(k, sym_wp) * PI / real(n_ord, sym_wp)
          ax = (/ cos(angle), sin(angle), 0.0d0 /)
          if (mod(n_ord, 2) == 1) then
            cid = n_c_base + 1
          else
            cid = n_c_base + 1 + mod(k, 2)
          end if
          idx = idx + 1
          call set_op_entry(ops(idx), sym_rotmat_axis(ax, PI), SYM_OP_CN, 2, 1, ax, cid)
        end do
      end if

    case (PG_FAM_DNH)
      call generate_standard_ops(PG_FAM_DN, n_ord, n_base, base_ops)
      nops = 2 * n_base
      if (n_ord == 2) then
        n_c_base = 4
      else if (mod(n_ord, 2) == 0) then
        n_c_base = n_ord / 2 + 3
      else
        n_c_base = (n_ord - 1) / 2 + 2
      end if
      allocate(ops(nops))
      ops(1:n_base) = base_ops(1:n_base)
      if (mod(n_ord, 2) == 0) then
        ! Even n: exact direct product Dn x Ci (automatically handles D4h vs D6h sv/sd!)
        do g = 1, n_base
          call classify_matrix_meta(matmul(R_i, base_ops(g)%R_std), ops(n_base + g), &
                                    base_ops(g)%class_id + n_c_base)
        end do
      else
        ! Odd n: exact direct product Dn x Cs(sigma_h)
        do g = 1, n_base
          call classify_matrix_meta(matmul(R_sh, base_ops(g)%R_std), ops(n_base + g), &
                                    base_ops(g)%class_id + n_c_base)
        end do
      end if
      deallocate(base_ops)

    case (PG_FAM_DND)
      if (mod(n_ord, 2) == 1) then
        ! Odd n (D3d, D5d, ...): exact direct product Dn x Ci!
        call generate_standard_ops(PG_FAM_DN, n_ord, n_base, base_ops)
        nops = 2 * n_base
        n_c_base = (n_ord - 1) / 2 + 2
        allocate(ops(nops))
        ops(1:n_base) = base_ops(1:n_base)
        do g = 1, n_base
          call classify_matrix_meta(matmul(R_i, base_ops(g)%R_std), ops(n_base + g), &
                                    base_ops(g)%class_id + n_c_base)
        end do
        deallocate(base_ops)
      else
        ! Even n (D2d, D4d, D6d, ...): <S_{2n}, C2'(x)> (order 4n, no i)
        call generate_standard_ops(PG_FAM_S2N, n_ord, n_base, base_ops)
        nops = 2 * n_base
        n_c_base = n_ord + 1
        allocate(ops(nops))
        ops(1:n_base) = base_ops(1:n_base)
        deallocate(base_ops)
        idx = n_base
        ! n perpendicular C2' axes at angles k*pi/n (k = 0..n-1) -> class n_c_base + 1
        do k = 0, n_ord - 1
          angle = real(k, sym_wp) * PI / real(n_ord, sym_wp)
          ax = (/ cos(angle), sin(angle), 0.0d0 /)
          idx = idx + 1
          call set_op_entry(ops(idx), sym_rotmat_axis(ax, PI), SYM_OP_CN, 2, 1, ax, n_c_base + 1)
        end do
        ! n dihedral planes sigma_d bisecting C2' at angles (k+0.5)*pi/n -> class n_c_base + 2
        do k = 0, n_ord - 1
          angle = (real(k, sym_wp) + 0.5d0) * PI / real(n_ord, sym_wp)
          ax = (/ -sin(angle), cos(angle), 0.0d0 /)
          idx = idx + 1
          call set_op_entry(ops(idx), sym_reflmat_normal(ax), SYM_OP_SIGMA, 1, 1, ax, n_c_base + 2)
        end do
      end if

    case (PG_FAM_T)
      R_gen(:,:,1) = sym_rotmat_axis((/ 1.0d0, 1.0d0, 1.0d0 /), TWOPI / 3.0d0)
      R_gen(:,:,2) = sym_rotmat_axis((/ 0.0d0, 0.0d0, 1.0d0 /), PI)
      call generate_group_from_gens(R_gen(:,:,1:2), 2, 12, nops, ops)
      call assign_polyhedral_classes(PG_FAM_T, nops, ops)

    case (PG_FAM_TH)
      call generate_standard_ops(PG_FAM_T, 3, n_base, base_ops)
      nops = 24
      allocate(ops(24))
      ops(1:12) = base_ops(1:12)
      do g = 1, 12
        call classify_matrix_meta(matmul(R_i, base_ops(g)%R_std), ops(12 + g), &
                                  base_ops(g)%class_id + 3)
      end do
      deallocate(base_ops)

    case (PG_FAM_TD)
      R_gen(:,:,1) = sym_rotmat_axis((/ 1.0d0, 1.0d0, 1.0d0 /), TWOPI / 3.0d0)
      R_gen(:,:,2) = sym_rotmat_axis((/ 0.0d0, 0.0d0, 1.0d0 /), PI)
      R_gen(:,:,3) = sym_reflmat_normal((/ 1.0d0, -1.0d0, 0.0d0 /))
      call generate_group_from_gens(R_gen(:,:,1:3), 3, 24, nops, ops)
      call assign_polyhedral_classes(PG_FAM_TD, nops, ops)

    case (PG_FAM_O)
      R_gen(:,:,1) = sym_rotmat_axis((/ 0.0d0, 0.0d0, 1.0d0 /), 0.5d0 * PI)
      R_gen(:,:,2) = sym_rotmat_axis((/ 1.0d0, 0.0d0, 0.0d0 /), 0.5d0 * PI)
      call generate_group_from_gens(R_gen(:,:,1:2), 2, 24, nops, ops)
      call assign_polyhedral_classes(PG_FAM_O, nops, ops)

    case (PG_FAM_OH)
      call generate_standard_ops(PG_FAM_O, 4, n_base, base_ops)
      nops = 48
      allocate(ops(48))
      ops(1:24) = base_ops(1:24)
      do g = 1, 24
        call classify_matrix_meta(matmul(R_i, base_ops(g)%R_std), ops(24 + g), &
                                  base_ops(g)%class_id + 5)
      end do
      deallocate(base_ops)

    case (PG_FAM_I)
      ! Generators: C5 about (0, 1, phi) and C5 about (phi, 0, 1) -> exact 60 ops of I
      R_gen(:,:,1) = sym_rotmat_axis((/ 0.0d0, 1.0d0, PHI /), TWOPI / 5.0d0)
      R_gen(:,:,2) = sym_rotmat_axis((/ PHI, 0.0d0, 1.0d0 /), TWOPI / 5.0d0)
      call generate_group_from_gens(R_gen(:,:,1:2), 2, 60, nops, ops)
      call assign_polyhedral_classes(PG_FAM_I, nops, ops)

    case (PG_FAM_IH)
      call generate_standard_ops(PG_FAM_I, 5, n_base, base_ops)
      nops = 120
      allocate(ops(120))
      ops(1:60) = base_ops(1:60)
      do g = 1, 60
        call classify_matrix_meta(matmul(R_i, base_ops(g)%R_std), ops(60 + g), &
                                  base_ops(g)%class_id + 5)
      end do
      deallocate(base_ops)

    case default
      nops = 1
      allocate(ops(1))
      call set_op_entry(ops(1), eye3(), SYM_OP_E, 1, 1, z_ax, 1)
    end select
  end subroutine generate_standard_ops

  subroutine set_op_entry(op, R_std, op_kind, ord, pwr, axis, class_id)
    type(symop_t), intent(out) :: op
    real(sym_wp),  intent(in)  :: R_std(3,3), axis(3)
    integer,       intent(in)  :: op_kind, ord, pwr, class_id

    real(sym_wp) :: nrm
    op%R_std = R_std
    op%R = R_std
    op%op_kind = op_kind
    op%order = ord
    op%power = pwr
    nrm = norm2(axis)
    if (nrm > 1.0d-14) then
      op%axis = axis / nrm
    else
      op%axis = 0.0d0
    end if
    op%class_id = class_id
    op%max_err = 0.0d0
  end subroutine set_op_entry

  ! Deduce geometric kind, order, power, and axis directly from an orthogonal 3x3 matrix
  subroutine classify_matrix_meta(R_std, op, class_id)
    real(sym_wp),  intent(in)  :: R_std(3,3)
    type(symop_t), intent(out) :: op
    integer,       intent(in)  :: class_id

    real(sym_wp) :: d, tr, cth, ang, M(3,3), evals(3), evecs(3,3), ax(3), R_pow(3,3)
    integer :: ord, pwr, k, g

    d = det3(R_std)
    tr = R_std(1,1) + R_std(2,2) + R_std(3,3)

    if (d > 0.0d0) then
      if (tr > 2.999999d0) then
        call set_op_entry(op, R_std, SYM_OP_E, 1, 1, (/ 0.0d0, 0.0d0, 1.0d0 /), class_id)
        return
      end if
      cth = max(-1.0d0, min(1.0d0, 0.5d0 * (tr - 1.0d0)))
      ang = acos(cth)
      ! Axis is eigenvector of R_std with eigenvalue +1: null space of (R - I)^T (R - I)
      M = matmul(transpose(R_std - eye3()), R_std - eye3())
      call eig3x3_sym(M, evals, evecs)
      ax = evecs(:, 1)
      ! Determine reduced order n and power k from R^ord = I
      ord = 2
      R_pow = R_std
      do k = 2, 1000
        R_pow = matmul(R_pow, R_std)
        if (maxval(abs(R_pow - eye3())) < 1.0d-6) then
          ord = k
          exit
        end if
      end do
      pwr = max(1, nint(ang * real(ord, sym_wp) / TWOPI))
      g = gcd_int(ord, pwr)
      call set_op_entry(op, R_std, SYM_OP_CN, ord / g, pwr / g, ax, class_id)
    else
      if (tr < -2.999999d0) then
        call set_op_entry(op, R_std, SYM_OP_I, 2, 1, (/ 0.0d0, 0.0d0, 0.0d0 /), class_id)
        return
      end if
      if (tr > 0.999999d0) then
        ! Reflection plane: normal is eigenvector of R_std with eigenvalue -1
        M = matmul(transpose(R_std + eye3()), R_std + eye3())
        call eig3x3_sym(M, evals, evecs)
        ax = evecs(:, 1)
        call set_op_entry(op, R_std, SYM_OP_SIGMA, 1, 1, ax, class_id)
        return
      end if
      ! Improper rotation S_n^k: axis is eigenvector of R_std with eigenvalue -1
      M = matmul(transpose(R_std + eye3()), R_std + eye3())
      call eig3x3_sym(M, evals, evecs)
      ax = evecs(:, 1)
      cth = max(-1.0d0, min(1.0d0, 0.5d0 * (tr + 1.0d0)))
      ang = acos(cth)
      ! Find minimal order k >= 3 and odd power pwr matching cos(2*pi*pwr/k) == cth
      ord = 4; pwr = 1
      do k = 3, 2000
        ! Check both ang and (2*pi - ang) to capture odd powers > k/2 (e.g. S5^3)
        pwr = nint(ang * real(k, sym_wp) / TWOPI)
        if (pwr >= 1 .and. pwr < k .and. mod(pwr, 2) == 1) then
          if (abs(cos(TWOPI * real(pwr, sym_wp) / real(k, sym_wp)) - cth) < 1.0d-6) then
            ord = k
            exit
          end if
        end if
        pwr = k - pwr
        if (pwr >= 1 .and. pwr < k .and. mod(pwr, 2) == 1) then
          if (abs(cos(TWOPI * real(pwr, sym_wp) / real(k, sym_wp)) - cth) < 1.0d-6) then
            ord = k
            exit
          end if
        end if
      end do
      g = gcd_int(ord, pwr)
      call set_op_entry(op, R_std, SYM_OP_SN, ord / g, pwr / g, ax, class_id)
    end if
  end subroutine classify_matrix_meta

  ! Generate finite matrix group by BFS algebraic closure of exact 3x3 generators
  subroutine generate_group_from_gens(gens, ngen, max_ops, nops, ops)
    integer,                    intent(in)  :: ngen, max_ops
    real(sym_wp),               intent(in)  :: gens(3, 3, ngen)
    integer,                    intent(out) :: nops
    type(symop_t), allocatable, intent(out) :: ops(:)

    real(sym_wp), allocatable :: mats(:,:,:)
    real(sym_wp) :: prod(3,3)
    integer :: head, ig, k
    logical :: exists

    allocate(mats(3, 3, max_ops))
    nops = 1
    mats(:, :, 1) = eye3()
    head = 1

    do while (head <= nops)
      do ig = 1, ngen
        prod = matmul(mats(:, :, head), gens(:, :, ig))
        exists = .false.
        do k = 1, nops
          if (maxval(abs(prod - mats(:, :, k))) < 1.0d-6) then
            exists = .true.
            exit
          end if
        end do
        if (.not. exists .and. nops < max_ops) then
          nops = nops + 1
          mats(:, :, nops) = prod
        end if
      end do
      head = head + 1
    end do

    allocate(ops(nops))
    do k = 1, nops
      call classify_matrix_meta(mats(:, :, k), ops(k), 1)
    end do
    deallocate(mats)
  end subroutine generate_group_from_gens

  ! Assign exact Mulliken class_id to each matrix in T, Td, O, I directly from
  ! det(R), tr(R), and axis alignment in the canonical frame!
  subroutine assign_polyhedral_classes(family, nops, ops)
    integer,       intent(in)    :: family, nops
    type(symop_t), intent(inout) :: ops(nops)

    integer :: g
    real(sym_wp) :: tr, d, max_comp

    do g = 1, nops
      d = det3(ops(g)%R_std)
      tr = ops(g)%R_std(1,1) + ops(g)%R_std(2,2) + ops(g)%R_std(3,3)

      select case (family)
      case (PG_FAM_T)
        ! Classes: 1=E, 2=8C3, 3=3C2
        if (tr > 2.5d0) then
          ops(g)%class_id = 1
        else if (tr > -0.5d0) then
          ops(g)%class_id = 2
        else
          ops(g)%class_id = 3
        end if

      case (PG_FAM_TD)
        ! Classes: 1=E, 2=8C3, 3=3C2, 4=6S4, 5=6sd
        if (d > 0.0d0) then
          if (tr > 2.5d0) then
            ops(g)%class_id = 1
          else if (tr > -0.5d0) then
            ops(g)%class_id = 2
          else
            ops(g)%class_id = 3
          end if
        else
          if (tr > 0.5d0) then
            ops(g)%class_id = 5   ! sigma_d (tr = +1)
          else
            ops(g)%class_id = 4   ! S4 (tr = -1)
          end if
        end if

      case (PG_FAM_O)
        ! Classes: 1=E, 2=8C3, 3=3C2(=C4^2, axis along coord axes), 4=6C4, 5=6C2'(diag)
        if (tr > 2.5d0) then
          ops(g)%class_id = 1
        else if (tr > 0.5d0) then
          ops(g)%class_id = 4     ! C4 (tr = +1)
        else if (tr > -0.5d0) then
          ops(g)%class_id = 2     ! C3 (tr = 0)
        else
          ! Distinguish C2(coord axis, max_comp ~= 1) vs C2'(face diag, max_comp ~= 0.707)
          max_comp = maxval(abs(ops(g)%axis))
          if (max_comp > 0.9d0) then
            ops(g)%class_id = 3   ! 3C2
          else
            ops(g)%class_id = 5   ! 6C2'
          end if
        end if

      case (PG_FAM_I)
        ! Classes: 1=E, 2=12C5(tr=phi~=1.618), 3=12C5^2(tr=1-phi~=-0.618),
        !          4=20C3(tr=0), 5=15C2(tr=-1)
        if (tr > 2.5d0) then
          ops(g)%class_id = 1
        else if (tr > 1.0d0) then
          ops(g)%class_id = 2     ! 12C5
        else if (tr > -0.3d0) then
          ops(g)%class_id = 4     ! 20C3
        else if (tr > -0.8d0) then
          ops(g)%class_id = 3     ! 12C5^2
        else
          ops(g)%class_id = 5     ! 15C2
        end if
      end select
    end do
  end subroutine assign_polyhedral_classes

  !-----------------------------------------------------------------------------
  ! Build exact analytical double-precision real character table AND canonical
  ! class labels aligned 1-to-1 with ops(:)%class_id for every finite point group.
  !-----------------------------------------------------------------------------
  recursive subroutine build_character_table(family, n_ord, group_order, nclasses, cl_labels, ct)
    integer,                        intent(in)  :: family, n_ord, group_order
    integer,                        intent(out) :: nclasses
    character(len=10), allocatable, intent(out) :: cl_labels(:)
    type(chartab_t),                intent(out) :: ct

    integer :: nc, nr, k, m, nhalf, n_e, n_base_c, ir, g_val
    real(sym_wp) :: angle, ph1, ph2
    character(len=10), allocatable :: base_cl(:)
    type(chartab_t) :: base_ct
    character(len=6) :: e_str

    ph1 = PHI
    ph2 = 1.0d0 - PHI

    select case (family)

    case (PG_FAM_C1)
      nc = 1; nr = 1
      call alloc_chartab(nc, nr, cl_labels, ct)
      cl_labels(1) = 'E'
      ct%irrep_label(1) = 'A'; ct%irrep_dim(1) = 1; ct%chi(1, 1) = 1.0d0

    case (PG_FAM_CS)
      nc = 2; nr = 2
      call alloc_chartab(nc, nr, cl_labels, ct)
      cl_labels = (/ 'E         ', 'sh        ' /)
      ct%irrep_label = (/ 'A''    ', 'A"    ' /)
      ct%irrep_dim = (/ 1, 1 /)
      ct%chi(1, :) = (/ 1.0d0,  1.0d0 /)
      ct%chi(2, :) = (/ 1.0d0, -1.0d0 /)

    case (PG_FAM_CI)
      nc = 2; nr = 2
      call alloc_chartab(nc, nr, cl_labels, ct)
      cl_labels = (/ 'E         ', 'i         ' /)
      ct%irrep_label = (/ 'Ag    ', 'Au    ' /)
      ct%irrep_dim = (/ 1, 1 /)
      ct%chi(1, :) = (/ 1.0d0,  1.0d0 /)
      ct%chi(2, :) = (/ 1.0d0, -1.0d0 /)

    case (PG_FAM_CN)
      nhalf = n_ord / 2
      n_e = (n_ord - 1) / 2
      nc = nhalf + 1
      nr = nc
      call alloc_chartab(nc, nr, cl_labels, ct)

      cl_labels(1) = 'E'
      do k = 1, n_e
        call format_rot_class_label('C', n_ord, k, cl_labels(1 + k))
      end do
      if (mod(n_ord, 2) == 0) cl_labels(nc) = 'C2'

      ! Row 1: A
      ir = 1
      ct%irrep_label(ir) = 'A'; ct%irrep_dim(ir) = 1
      ct%chi(ir, :) = 1.0d0

      ! Optional B (even n)
      if (mod(n_ord, 2) == 0) then
        ir = ir + 1
        ct%irrep_label(ir) = 'B'; ct%irrep_dim(ir) = 1
        ct%chi(ir, 1) = 1.0d0
        do k = 1, n_e
          ct%chi(ir, 1 + k) = real((-1)**k, sym_wp)
        end do
        ct%chi(ir, nc) = real((-1)**nhalf, sym_wp)
      end if

      ! Complex-conjugate 2D real pairs E / E1, E2, ...
      do m = 1, n_e
        ir = ir + 1
        if (n_e == 1) then
          ct%irrep_label(ir) = 'E'
        else
          write(e_str, '("E",i0)') m
          ct%irrep_label(ir) = trim(e_str)
        end if
        ct%irrep_dim(ir) = 2
        ct%is_complex_pair(ir) = .true.
        ct%chi(ir, 1) = 2.0d0
        do k = 1, n_e
          angle = TWOPI * real(m * k, sym_wp) / real(n_ord, sym_wp)
          ct%chi(ir, 1 + k) = 2.0d0 * cos(angle)
        end do
        if (mod(n_ord, 2) == 0) ct%chi(ir, nc) = 2.0d0 * real((-1)**m, sym_wp)
      end do

    case (PG_FAM_S2N)
      if (mod(n_ord, 2) == 0) then
        ! Cyclic of order 2n (S4, S8, S12, ...)
        nc = n_ord + 1
        nr = nc
        call alloc_chartab(nc, nr, cl_labels, ct)
        cl_labels(1) = 'E'
        do k = 1, n_ord - 1
          if (mod(k, 2) == 1) then
            call format_rot_class_label('S', 2 * n_ord, k, cl_labels(1 + k))
          else
            call format_rot_class_label('C', n_ord, k / 2, cl_labels(1 + k))
          end if
        end do
        cl_labels(nc) = 'C2'

        ct%irrep_label(1) = 'A'; ct%irrep_dim(1) = 1; ct%chi(1, :) = 1.0d0
        ct%irrep_label(2) = 'B'; ct%irrep_dim(2) = 1
        do k = 0, n_ord
          ct%chi(2, 1 + k) = real((-1)**k, sym_wp)
        end do
        do m = 1, n_ord - 1
          ir = 2 + m
          if (n_ord == 2) then
            ct%irrep_label(ir) = 'E'
          else
            write(e_str, '("E",i0)') m
            ct%irrep_label(ir) = trim(e_str)
          end if
          ct%irrep_dim(ir) = 2
          ct%is_complex_pair(ir) = .true.
          do k = 0, n_ord
            ct%chi(ir, 1 + k) = 2.0d0 * cos(PI * real(m * k, sym_wp) / real(n_ord, sym_wp))
          end do
        end do
      else
        ! Odd n (S6, S10, ...): exact direct product Cn x Ci
        call build_character_table(PG_FAM_CN, n_ord, n_ord, n_base_c, base_cl, base_ct)
        call direct_product_chartab(base_cl, base_ct, 'g', 'u', n_base_c, cl_labels, ct)
        ! Rename i*E -> 'i' and i*Cn^k -> S_{2n}^j
        cl_labels(n_base_c + 1) = 'i'
        do k = 1, (n_ord - 1) / 2
          ! i * C_n^k has improper angle pi + 2*pi*k/n = 2*pi*(n + 2k)/(2n),
          ! equivalent to S_{2n}^{n - 2k} (odd power in [1, n-2])
          call format_rot_class_label('S', 2 * n_ord, n_ord - 2 * k, cl_labels(n_base_c + 1 + k))
        end do
        deallocate(base_cl)
        call free_chartab(base_ct)
        nc = ct%nclass
      end if

    case (PG_FAM_CNH)
      call build_character_table(PG_FAM_CN, n_ord, n_ord, n_base_c, base_cl, base_ct)
      if (mod(n_ord, 2) == 0) then
        ! Even n: Cn x Ci
        call direct_product_chartab(base_cl, base_ct, 'g', 'u', n_base_c, cl_labels, ct)
        cl_labels(n_base_c + 1) = 'i'
        do k = 1, (n_ord - 1) / 2
          ! i * C_n^k -> S_n^{n/2 - k} (reduced)
          g_val = abs(n_ord / 2 - k)
          call format_rot_class_label('S', n_ord, g_val, cl_labels(n_base_c + 1 + k))
        end do
        cl_labels(2 * n_base_c) = 'sh'
      else
        ! Odd n: Cn x Cs(sigma_h)
        call direct_product_chartab(base_cl, base_ct, '''', '"', n_base_c, cl_labels, ct)
        cl_labels(n_base_c + 1) = 'sh'
        do k = 1, (n_ord - 1) / 2
          call format_rot_class_label('S', n_ord, k, cl_labels(n_base_c + 1 + k))
        end do
      end if
      deallocate(base_cl)
      call free_chartab(base_ct)
      nc = ct%nclass

    case (PG_FAM_CNV)
      nhalf = n_ord / 2
      n_e = (n_ord - 1) / 2
      if (mod(n_ord, 2) == 0) then
        nc = nhalf + 3
      else
        nc = n_e + 2
      end if
      nr = nc
      call alloc_chartab(nc, nr, cl_labels, ct)

      cl_labels(1) = 'E'
      do k = 1, n_e
        call format_rot_class_label('C', n_ord, k, cl_labels(1 + k))
      end do
      if (mod(n_ord, 2) == 0) then
        cl_labels(nhalf + 1) = 'C2'
        if (n_ord == 2) then
          cl_labels(nhalf + 2) = 'sv(xz)'
          cl_labels(nhalf + 3) = 'sv(yz)'
        else
          write(cl_labels(nhalf + 2), '(i0,"sv")') nhalf
          write(cl_labels(nhalf + 3), '(i0,"sd")') nhalf
        end if
      else
        write(cl_labels(n_e + 2), '(i0,"sv")') n_ord
      end if

      ! A1, A2
      ir = 1
      ct%irrep_label(ir) = 'A1'; ct%irrep_dim(ir) = 1; ct%chi(ir, :) = 1.0d0
      ir = 2
      ct%irrep_label(ir) = 'A2'; ct%irrep_dim(ir) = 1
      ct%chi(ir, 1:nhalf + 1) = 1.0d0
      ct%chi(ir, nhalf + 2:nc) = -1.0d0

      ! B1, B2 (even n)
      if (mod(n_ord, 2) == 0) then
        ir = 3
        ct%irrep_label(ir) = 'B1'; ct%irrep_dim(ir) = 1
        ct%chi(ir, 1) = 1.0d0
        do k = 1, n_e
          ct%chi(ir, 1 + k) = real((-1)**k, sym_wp)
        end do
        ct%chi(ir, nhalf + 1) = real((-1)**nhalf, sym_wp)
        ct%chi(ir, nhalf + 2) =  1.0d0   ! sv(xz) -> +1
        ct%chi(ir, nhalf + 3) = -1.0d0   ! sd/sv(yz) -> -1

        ir = 4
        ct%irrep_label(ir) = 'B2'; ct%irrep_dim(ir) = 1
        ct%chi(ir, 1:nhalf + 1) = ct%chi(3, 1:nhalf + 1)
        ct%chi(ir, nhalf + 2) = -1.0d0
        ct%chi(ir, nhalf + 3) =  1.0d0
      end if

      ! E / E1, E2, ... (true real 2D irreps)
      do m = 1, n_e
        ir = ir + 1
        if (n_e == 1) then
          ct%irrep_label(ir) = 'E'
        else
          write(e_str, '("E",i0)') m
          ct%irrep_label(ir) = trim(e_str)
        end if
        ct%irrep_dim(ir) = 2
        ct%chi(ir, 1) = 2.0d0
        do k = 1, n_e
          ct%chi(ir, 1 + k) = 2.0d0 * cos(TWOPI * real(m * k, sym_wp) / real(n_ord, sym_wp))
        end do
        if (mod(n_ord, 2) == 0) ct%chi(ir, nhalf + 1) = 2.0d0 * real((-1)**m, sym_wp)
        ct%chi(ir, nhalf + 2:nc) = 0.0d0
      end do

    case (PG_FAM_DN)
      if (n_ord == 2) then
        nc = 4; nr = 4
        call alloc_chartab(nc, nr, cl_labels, ct)
        cl_labels = (/ 'E         ', 'C2(z)     ', 'C2(y)     ', 'C2(x)     ' /)
        ct%irrep_label = (/ 'A     ', 'B1    ', 'B2    ', 'B3    ' /)
        ct%irrep_dim = (/ 1, 1, 1, 1 /)
        ct%chi(1, :) = (/ 1.0d0,  1.0d0,  1.0d0,  1.0d0 /)
        ct%chi(2, :) = (/ 1.0d0,  1.0d0, -1.0d0, -1.0d0 /)
        ct%chi(3, :) = (/ 1.0d0, -1.0d0,  1.0d0, -1.0d0 /)
        ct%chi(4, :) = (/ 1.0d0, -1.0d0, -1.0d0,  1.0d0 /)
      else
        ! Isomorphic to Cnv with sv -> C2', sd -> C2"
        call build_character_table(PG_FAM_CNV, n_ord, group_order, nc, cl_labels, ct)
        nhalf = n_ord / 2
        if (mod(n_ord, 2) == 0) then
          write(cl_labels(nhalf + 2), '(i0,"C2''")') nhalf
          write(cl_labels(nhalf + 3), '(i0,"C2""")') nhalf
        else
          write(cl_labels(nc), '(i0,"C2''")') n_ord
        end if
      end if

    case (PG_FAM_DNH)
      call build_character_table(PG_FAM_DN, n_ord, group_order / 2, n_base_c, base_cl, base_ct)
      if (mod(n_ord, 2) == 0) then
        ! Even n: exact direct product Dn x Ci
        call direct_product_chartab(base_cl, base_ct, 'g', 'u', n_base_c, cl_labels, ct)
        if (n_ord == 2) then
          cl_labels(5) = 'i'
          cl_labels(6) = 's(xy)'
          cl_labels(7) = 's(xz)'
          cl_labels(8) = 's(yz)'
        else
          nhalf = n_ord / 2
          n_e = (n_ord - 1) / 2
          cl_labels(n_base_c + 1) = 'i'
          do k = 1, n_e
            g_val = abs(nhalf - k)
            call format_rot_class_label('S', n_ord, g_val, cl_labels(n_base_c + 1 + k))
          end do
          cl_labels(n_base_c + nhalf + 1) = 'sh'
          if (mod(n_ord, 4) == 0) then
            ! i * C2' = sv, i * C2" = sd (D4h, D8h, D12h, ...)
            write(cl_labels(n_base_c + nhalf + 2), '(i0,"sv")') nhalf
            write(cl_labels(n_base_c + nhalf + 3), '(i0,"sd")') nhalf
          else
            ! i * C2' = sd, i * C2" = sv (D6h, D10h, D14h, ...)
            write(cl_labels(n_base_c + nhalf + 2), '(i0,"sd")') nhalf
            write(cl_labels(n_base_c + nhalf + 3), '(i0,"sv")') nhalf
          end if
        end if
      else
        ! Odd n: exact direct product Dn x Cs(sigma_h)
        call direct_product_chartab(base_cl, base_ct, '''', '"', n_base_c, cl_labels, ct)
        n_e = (n_ord - 1) / 2
        cl_labels(n_base_c + 1) = 'sh'
        do k = 1, n_e
          call format_rot_class_label('S', n_ord, k, cl_labels(n_base_c + 1 + k))
        end do
        write(cl_labels(2 * n_base_c), '(i0,"sv")') n_ord
      end if
      deallocate(base_cl)
      call free_chartab(base_ct)
      nc = ct%nclass

    case (PG_FAM_DND)
      if (mod(n_ord, 2) == 1) then
        ! Odd n: exact direct product Dn x Ci
        call build_character_table(PG_FAM_DN, n_ord, group_order / 2, n_base_c, base_cl, base_ct)
        call direct_product_chartab(base_cl, base_ct, 'g', 'u', n_base_c, cl_labels, ct)
        n_e = (n_ord - 1) / 2
        cl_labels(n_base_c + 1) = 'i'
        do k = 1, n_e
          call format_rot_class_label('S', 2 * n_ord, n_ord - 2 * k, cl_labels(n_base_c + 1 + k))
        end do
        write(cl_labels(2 * n_base_c), '(i0,"sd")') n_ord
        deallocate(base_cl)
        call free_chartab(base_ct)
        nc = ct%nclass
      else
        ! Even n (D2d, D4d, D6d, ...): isomorphic to D_{2n}
        nc = n_ord + 3
        nr = nc
        call alloc_chartab(nc, nr, cl_labels, ct)
        cl_labels(1) = 'E'
        do k = 1, n_ord - 1
          if (mod(k, 2) == 1) then
            call format_rot_class_label('S', 2 * n_ord, k, cl_labels(1 + k))
          else
            call format_rot_class_label('C', n_ord, k / 2, cl_labels(1 + k))
          end if
        end do
        cl_labels(n_ord + 1) = 'C2'
        write(cl_labels(n_ord + 2), '(i0,"C2''")') n_ord
        write(cl_labels(n_ord + 3), '(i0,"sd")') n_ord

        ct%irrep_label(1) = 'A1'; ct%irrep_dim(1) = 1; ct%chi(1, :) = 1.0d0
        ct%irrep_label(2) = 'A2'; ct%irrep_dim(2) = 1
        ct%chi(2, 1:n_ord + 1) = 1.0d0; ct%chi(2, n_ord + 2:nc) = -1.0d0

        ct%irrep_label(3) = 'B1'; ct%irrep_dim(3) = 1
        do k = 0, n_ord
          ct%chi(3, 1 + k) = real((-1)**k, sym_wp)
        end do
        ct%chi(3, n_ord + 2) =  1.0d0
        ct%chi(3, n_ord + 3) = -1.0d0

        ct%irrep_label(4) = 'B2'; ct%irrep_dim(4) = 1
        ct%chi(4, 1:n_ord + 1) = ct%chi(3, 1:n_ord + 1)
        ct%chi(4, n_ord + 2) = -1.0d0
        ct%chi(4, n_ord + 3) =  1.0d0

        do m = 1, n_ord - 1
          ir = 4 + m
          if (n_ord == 2) then
            ct%irrep_label(ir) = 'E'
          else
            write(e_str, '("E",i0)') m
            ct%irrep_label(ir) = trim(e_str)
          end if
          ct%irrep_dim(ir) = 2
          do k = 0, n_ord
            ct%chi(ir, 1 + k) = 2.0d0 * cos(PI * real(m * k, sym_wp) / real(n_ord, sym_wp))
          end do
          ct%chi(ir, n_ord + 2:nc) = 0.0d0
        end do
      end if

    case (PG_FAM_T)
      nc = 3; nr = 3
      call alloc_chartab(nc, nr, cl_labels, ct)
      cl_labels = (/ 'E         ', '8C3       ', '3C2       ' /)
      ct%irrep_label = (/ 'A     ', 'E     ', 'T     ' /)
      ct%irrep_dim = (/ 1, 2, 3 /)
      ct%is_complex_pair = (/ .false., .true., .false. /)
      ct%chi(1, :) = (/ 1.0d0,  1.0d0,  1.0d0 /)
      ct%chi(2, :) = (/ 2.0d0, -1.0d0,  2.0d0 /)
      ct%chi(3, :) = (/ 3.0d0,  0.0d0, -1.0d0 /)

    case (PG_FAM_TH)
      call build_character_table(PG_FAM_T, 3, 12, n_base_c, base_cl, base_ct)
      call direct_product_chartab(base_cl, base_ct, 'g', 'u', n_base_c, cl_labels, ct)
      cl_labels(4) = 'i'; cl_labels(5) = '8S6'; cl_labels(6) = '3sh'
      deallocate(base_cl)
      call free_chartab(base_ct)
      nc = 6

    case (PG_FAM_TD)
      nc = 5; nr = 5
      call alloc_chartab(nc, nr, cl_labels, ct)
      cl_labels = (/ 'E         ', '8C3       ', '3C2       ', '6S4       ', '6sd       ' /)
      ct%irrep_label = (/ 'A1    ', 'A2    ', 'E     ', 'T1    ', 'T2    ' /)
      ct%irrep_dim = (/ 1, 1, 2, 3, 3 /)
      ct%chi(1, :) = (/ 1.0d0,  1.0d0,  1.0d0,  1.0d0,  1.0d0 /)
      ct%chi(2, :) = (/ 1.0d0,  1.0d0,  1.0d0, -1.0d0, -1.0d0 /)
      ct%chi(3, :) = (/ 2.0d0, -1.0d0,  2.0d0,  0.0d0,  0.0d0 /)
      ct%chi(4, :) = (/ 3.0d0,  0.0d0, -1.0d0,  1.0d0, -1.0d0 /)
      ct%chi(5, :) = (/ 3.0d0,  0.0d0, -1.0d0, -1.0d0,  1.0d0 /)

    case (PG_FAM_O)
      nc = 5; nr = 5
      call alloc_chartab(nc, nr, cl_labels, ct)
      cl_labels = (/ 'E         ', '8C3       ', '3C2       ', '6C4       ', '6C2''      ' /)
      ct%irrep_label = (/ 'A1    ', 'A2    ', 'E     ', 'T1    ', 'T2    ' /)
      ct%irrep_dim = (/ 1, 1, 2, 3, 3 /)
      ct%chi(1, :) = (/ 1.0d0,  1.0d0,  1.0d0,  1.0d0,  1.0d0 /)
      ct%chi(2, :) = (/ 1.0d0,  1.0d0,  1.0d0, -1.0d0, -1.0d0 /)
      ct%chi(3, :) = (/ 2.0d0, -1.0d0,  2.0d0,  0.0d0,  0.0d0 /)
      ct%chi(4, :) = (/ 3.0d0,  0.0d0, -1.0d0,  1.0d0, -1.0d0 /)
      ct%chi(5, :) = (/ 3.0d0,  0.0d0, -1.0d0, -1.0d0,  1.0d0 /)

    case (PG_FAM_OH)
      call build_character_table(PG_FAM_O, 4, 24, n_base_c, base_cl, base_ct)
      call direct_product_chartab(base_cl, base_ct, 'g', 'u', n_base_c, cl_labels, ct)
      cl_labels(6)  = 'i'
      cl_labels(7)  = '8S6'
      cl_labels(8)  = '3sh'
      cl_labels(9)  = '6S4'
      cl_labels(10) = '6sd'
      deallocate(base_cl)
      call free_chartab(base_ct)
      nc = 10

    case (PG_FAM_I)
      nc = 5; nr = 5
      call alloc_chartab(nc, nr, cl_labels, ct)
      cl_labels = (/ 'E         ', '12C5      ', '12C5^2    ', '20C3      ', '15C2      ' /)
      ct%irrep_label = (/ 'A     ', 'T1    ', 'T2    ', 'G     ', 'H     ' /)
      ct%irrep_dim = (/ 1, 3, 3, 4, 5 /)
      ct%chi(1, :) = (/ 1.0d0,  1.0d0,  1.0d0,  1.0d0,  1.0d0 /)
      ct%chi(2, :) = (/ 3.0d0,    ph1,    ph2,  0.0d0, -1.0d0 /)
      ct%chi(3, :) = (/ 3.0d0,    ph2,    ph1,  0.0d0, -1.0d0 /)
      ct%chi(4, :) = (/ 4.0d0, -1.0d0, -1.0d0,  1.0d0,  0.0d0 /)
      ct%chi(5, :) = (/ 5.0d0,  0.0d0,  0.0d0, -1.0d0,  1.0d0 /)

    case (PG_FAM_IH)
      call build_character_table(PG_FAM_I, 5, 60, n_base_c, base_cl, base_ct)
      call direct_product_chartab(base_cl, base_ct, 'g', 'u', n_base_c, cl_labels, ct)
      ! Note: i*C5 = S10^3, i*C5^2 = S10!
      cl_labels(6)  = 'i'
      cl_labels(7)  = '12S10^3'
      cl_labels(8)  = '12S10'
      cl_labels(9)  = '20S6'
      cl_labels(10) = '15s'
      deallocate(base_cl)
      call free_chartab(base_ct)
      nc = 10

    case default
      nc = 1; nr = 1
      call alloc_chartab(nc, nr, cl_labels, ct)
      cl_labels(1) = 'E'
      ct%irrep_label(1) = 'A'; ct%irrep_dim(1) = 1; ct%chi(1, 1) = 1.0d0
    end select

    nclasses = nc
    ! Set exact projector prefactors: d/|G| for real irreps, 1/|G| for complex pairs
    do ir = 1, ct%nirrep
      if (ct%is_complex_pair(ir)) then
        ct%proj_factor(ir) = 0.5d0 * real(ct%irrep_dim(ir), sym_wp) / real(group_order, sym_wp)
      else
        ct%proj_factor(ir) = real(ct%irrep_dim(ir), sym_wp) / real(group_order, sym_wp)
      end if
    end do
  end subroutine build_character_table

  subroutine alloc_chartab(nc, nr, cl_labels, ct)
    integer,                        intent(in)  :: nc, nr
    character(len=10), allocatable, intent(out) :: cl_labels(:)
    type(chartab_t),                intent(out) :: ct

    ct%nclass = nc
    ct%nirrep = nr
    allocate(cl_labels(nc))
    allocate(ct%irrep_label(nr), ct%irrep_dim(nr), ct%is_complex_pair(nr))
    allocate(ct%proj_factor(nr), ct%chi(nr, nc))
    cl_labels = ' '
    ct%irrep_label = ' '
    ct%irrep_dim = 1
    ct%is_complex_pair = .false.
    ct%proj_factor = 0.0d0
    ct%chi = 0.0d0
  end subroutine alloc_chartab

  subroutine free_chartab(ct)
    type(chartab_t), intent(inout) :: ct
    if (allocated(ct%irrep_label)) deallocate(ct%irrep_label)
    if (allocated(ct%irrep_dim)) deallocate(ct%irrep_dim)
    if (allocated(ct%is_complex_pair)) deallocate(ct%is_complex_pair)
    if (allocated(ct%proj_factor)) deallocate(ct%proj_factor)
    if (allocated(ct%chi)) deallocate(ct%chi)
    ct%nclass = 0
    ct%nirrep = 0
  end subroutine free_chartab

  ! Build direct product character table G x {+, -} (for Ci -> g/u, Cs -> '/")
  subroutine direct_product_chartab(base_cl, base_ct, suf_pos, suf_neg, nb, cl_labels, ct)
    integer,                        intent(in)  :: nb
    character(len=10),              intent(in)  :: base_cl(nb)
    type(chartab_t),                intent(in)  :: base_ct
    character(len=1),               intent(in)  :: suf_pos, suf_neg
    character(len=10), allocatable, intent(out) :: cl_labels(:)
    type(chartab_t),                intent(out) :: ct

    integer :: nr_b, ir

    nr_b = base_ct%nirrep
    call alloc_chartab(2 * nb, 2 * nr_b, cl_labels, ct)
    cl_labels(1:nb) = base_cl(1:nb)
    cl_labels(nb + 1:2 * nb) = base_cl(1:nb)

    do ir = 1, nr_b
      ct%irrep_label(ir) = trim(base_ct%irrep_label(ir)) // suf_pos
      ct%irrep_dim(ir) = base_ct%irrep_dim(ir)
      ct%is_complex_pair(ir) = base_ct%is_complex_pair(ir)
      ct%chi(ir, 1:nb) = base_ct%chi(ir, 1:nb)
      ct%chi(ir, nb + 1:2 * nb) = base_ct%chi(ir, 1:nb)

      ct%irrep_label(nr_b + ir) = trim(base_ct%irrep_label(ir)) // suf_neg
      ct%irrep_dim(nr_b + ir) = base_ct%irrep_dim(ir)
      ct%is_complex_pair(nr_b + ir) = base_ct%is_complex_pair(ir)
      ct%chi(nr_b + ir, 1:nb) = base_ct%chi(ir, 1:nb)
      ct%chi(nr_b + ir, nb + 1:2 * nb) = -base_ct%chi(ir, 1:nb)
    end do
  end subroutine direct_product_chartab

  ! Format reduced class label such as '2C6', '2C3', '2C5^2', '2S5^3', '2S10^3'
  subroutine format_rot_class_label(prefix, n_ord, k_pwr, label)
    character(len=1),  intent(in)  :: prefix
    integer,           intent(in)  :: n_ord, k_pwr
    character(len=10), intent(out) :: label

    integer :: g, nr, kr
    g = gcd_int(n_ord, max(k_pwr, 1))
    nr = n_ord / g
    kr = max(k_pwr, 1) / g
    ! For odd-order improper rotations S_nr^kr, improper powers must be odd:
    ! sigma_h * R_z(2*pi*kr/nr) = S_nr^{-(nr-kr)} when kr is even.
    if (prefix == 'S' .and. mod(nr, 2) == 1 .and. mod(kr, 2) == 0) then
      kr = nr - kr
    end if
    if (kr == 1) then
      write(label, '("2",a1,i0)') prefix, nr
    else
      write(label, '("2",a1,i0,"^",i0)') prefix, nr, kr
    end if
  end subroutine format_rot_class_label

!===============================================================================
! SECTION 6: FINALIZATION, CONTINUOUS GROUPS & EQUIVALENCE ORBITS
!===============================================================================

  subroutine finalize_finite_group(cand, natoms, atnum, xyz, sh, tol, info)
    type(cand_group_t),  intent(in)    :: cand
    integer,             intent(in)    :: natoms
    integer,             intent(in)    :: atnum(natoms)
    real(sym_wp),        intent(in)    :: xyz(3, natoms), tol
    type(atom_shells_t), intent(in)    :: sh
    type(sym_info_t),    intent(inout) :: info

    integer :: g, c, cnt, pos, nops, nclasses
    real(sym_wp) :: F(3,3), R_mol(3,3), err_g, max_err
    logical :: ok
    character(len=10), allocatable :: cl_labels(:)

    F = cand%axes
    info%pg_family = cand%family
    info%pg_n = cand%n
    info%axes = F
    info%is_linear = .false.
    info%is_atom = .false.
    call format_pg_label(cand%family, cand%n, info%pg_label)

    call generate_standard_ops(cand%family, cand%n, nops, info%ops)
    info%nops = nops
    info%group_order = nops

    max_err = 0.0d0
    do g = 1, nops
      R_mol = matmul(matmul(F, info%ops(g)%R_std), transpose(F))
      info%ops(g)%R = R_mol
      if (norm2(info%ops(g)%axis) > 1.0d-14) then
        info%ops(g)%axis = matmul(F, info%ops(g)%axis)
        info%ops(g)%axis = info%ops(g)%axis / max(norm2(info%ops(g)%axis), 1.0d-15)
      end if
      allocate(info%ops(g)%perm(natoms))
      call check_op_coord(natoms, atnum, xyz, sh, R_mol, tol, ok, info%ops(g)%perm, err_g)
      if (.not. ok) then
        ! Should never occur for a verified candidate; protect with wider check
        call check_op_coord(natoms, atnum, xyz, sh, R_mol, max(10.0d0 * tol, 1.0d-3), &
                            ok, info%ops(g)%perm, err_g)
      end if
      info%ops(g)%max_err = err_g
      if (err_g > max_err) max_err = err_g
    end do
    info%max_sym_err = max_err

    ! Build exact analytical character table and class lists
    call build_character_table(cand%family, cand%n, nops, nclasses, cl_labels, info%chartab)
    info%nclasses = nclasses
    allocate(info%classes(nclasses))
    do c = 1, nclasses
      cnt = 0
      do g = 1, nops
        if (info%ops(g)%class_id == c) cnt = cnt + 1
      end do
      info%classes(c)%label = cl_labels(c)
      info%classes(c)%size = cnt
      allocate(info%classes(c)%op_idx(cnt))
      pos = 0
      do g = 1, nops
        if (info%ops(g)%class_id == c) then
          pos = pos + 1
          info%classes(c)%op_idx(pos) = g
        end if
      end do
      if (cnt > 0) info%classes(c)%rep_op = info%classes(c)%op_idx(1)
    end do
    deallocate(cl_labels)

    ! Set algebraic properties (abelian, chiral, polar)
    call set_pg_properties(cand%family, cand%n, info)

    ! Compute transitive symmetry-equivalent atom classes
    call compute_equiv_atoms(natoms, info)
  end subroutine finalize_finite_group

  ! Populate sym_info_t for continuous groups: Kh, Cinfv, Dinfh
  subroutine build_continuous_group(family, natoms, atnum, xyz, sh, F, tol, info)
    integer,             intent(in)    :: family, natoms, atnum(natoms)
    real(sym_wp),        intent(in)    :: xyz(3, natoms), F(3,3), tol
    type(atom_shells_t), intent(in)    :: sh
    type(sym_info_t),    intent(inout) :: info

    real(sym_wp) :: R_mol(3,3), err_g, max_err, z_ax(3), x_ax(3), y_ax(3)
    integer :: g
    logical :: ok

    info%pg_family = family
    info%pg_n = 0
    info%group_order = -1
    info%axes = F
    info%nclasses = 0
    call format_pg_label(family, 0, info%pg_label)

    z_ax = (/ 0.0d0, 0.0d0, 1.0d0 /)
    x_ax = (/ 1.0d0, 0.0d0, 0.0d0 /)
    y_ax = (/ 0.0d0, 1.0d0, 0.0d0 /)

    select case (family)
    case (PG_FAM_KH)
      info%is_atom = .true.
      info%is_linear = .false.
      info%nops = 1
      allocate(info%ops(1))
      call set_op_entry(info%ops(1), eye3(), SYM_OP_E, 1, 1, z_ax, 1)

    case (PG_FAM_CINFV)
      info%is_atom = .false.
      info%is_linear = .true.
      ! Representative generators: E and sigma_v(xz)
      info%nops = 2
      allocate(info%ops(2))
      call set_op_entry(info%ops(1), eye3(), SYM_OP_E, 1, 1, z_ax, 1)
      call set_op_entry(info%ops(2), sym_reflmat_normal(y_ax), SYM_OP_SIGMA, 1, 1, y_ax, 2)

    case (PG_FAM_DINFH)
      info%is_atom = .false.
      info%is_linear = .true.
      ! Representative generators: E, i, sigma_h, sigma_v(xz), C2(x)
      info%nops = 5
      allocate(info%ops(5))
      call set_op_entry(info%ops(1), eye3(), SYM_OP_E, 1, 1, z_ax, 1)
      call set_op_entry(info%ops(2), -eye3(), SYM_OP_I, 2, 1, (/ 0.0d0, 0.0d0, 0.0d0 /), 2)
      call set_op_entry(info%ops(3), sym_reflmat_normal(z_ax), SYM_OP_SIGMA, 1, 1, z_ax, 3)
      call set_op_entry(info%ops(4), sym_reflmat_normal(y_ax), SYM_OP_SIGMA, 1, 1, y_ax, 4)
      call set_op_entry(info%ops(5), sym_rotmat_axis(x_ax, PI), SYM_OP_CN, 2, 1, x_ax, 5)
    end select

    max_err = 0.0d0
    do g = 1, info%nops
      R_mol = matmul(matmul(F, info%ops(g)%R_std), transpose(F))
      info%ops(g)%R = R_mol
      if (norm2(info%ops(g)%axis) > 1.0d-14) then
        info%ops(g)%axis = matmul(F, info%ops(g)%axis)
        info%ops(g)%axis = info%ops(g)%axis / max(norm2(info%ops(g)%axis), 1.0d-15)
      end if
      allocate(info%ops(g)%perm(natoms))
      call check_op_coord(natoms, atnum, xyz, sh, R_mol, tol, ok, info%ops(g)%perm, err_g)
      if (.not. ok) then
        call check_op_coord(natoms, atnum, xyz, sh, R_mol, max(10.0d0 * tol, 1.0d-3), &
                            ok, info%ops(g)%perm, err_g)
      end if
      info%ops(g)%max_err = err_g
      if (err_g > max_err) max_err = err_g
    end do
    info%max_sym_err = max_err

    call set_pg_properties(family, 0, info)
    call compute_equiv_atoms(natoms, info)
  end subroutine build_continuous_group

  subroutine set_pg_properties(family, n_ord, info)
    integer,          intent(in)    :: family, n_ord
    type(sym_info_t), intent(inout) :: info

    select case (family)
    case (PG_FAM_C1)
      info%is_abelian = .true.;  info%is_chiral = .true.;  info%is_polar = .true.
    case (PG_FAM_CS)
      info%is_abelian = .true.;  info%is_chiral = .false.; info%is_polar = .true.
    case (PG_FAM_CI)
      info%is_abelian = .true.;  info%is_chiral = .false.; info%is_polar = .false.
    case (PG_FAM_CN)
      info%is_abelian = .true.;  info%is_chiral = .true.;  info%is_polar = .true.
    case (PG_FAM_S2N)
      info%is_abelian = .true.;  info%is_chiral = .false.; info%is_polar = .false.
    case (PG_FAM_CNH)
      info%is_abelian = .true.;  info%is_chiral = .false.; info%is_polar = .false.
    case (PG_FAM_CNV)
      info%is_abelian = (n_ord == 2); info%is_chiral = .false.; info%is_polar = .true.
    case (PG_FAM_DN)
      info%is_abelian = (n_ord == 2); info%is_chiral = .true.;  info%is_polar = .false.
    case (PG_FAM_DNH)
      info%is_abelian = (n_ord == 2); info%is_chiral = .false.; info%is_polar = .false.
    case (PG_FAM_DND)
      info%is_abelian = .false.; info%is_chiral = .false.; info%is_polar = .false.
    case (PG_FAM_T, PG_FAM_O, PG_FAM_I)
      info%is_abelian = .false.; info%is_chiral = .true.;  info%is_polar = .false.
    case (PG_FAM_TH, PG_FAM_TD, PG_FAM_OH, PG_FAM_IH, PG_FAM_DINFH, PG_FAM_KH)
      info%is_abelian = .false.; info%is_chiral = .false.; info%is_polar = .false.
    case (PG_FAM_CINFV)
      info%is_abelian = .false.; info%is_chiral = .false.; info%is_polar = .true.
    end select
  end subroutine set_pg_properties

  !-----------------------------------------------------------------------------
  ! Partition atoms into mathematically transitive equivalence classes (orbits)
  ! via union-find over all verified group permutations. Classes are ordered by
  ! their smallest member index, and members inside each class are sorted
  ! ascending.
  !-----------------------------------------------------------------------------
  subroutine compute_equiv_atoms(natoms, info)
    integer,          intent(in)    :: natoms
    type(sym_info_t), intent(inout) :: info

    integer, allocatable :: parent(:), root_to_cls(:), cls_cnt(:)
    integer :: i, j, g, ri, rj, ncls, max_sz, cid

    allocate(parent(natoms))
    do i = 1, natoms
      parent(i) = i
    end do

    ! Union every pair (i, perm_g(i)) across all stored symmetry operations
    do g = 1, info%nops
      do i = 1, natoms
        j = info%ops(g)%perm(i)
        if (j < 1 .or. j > natoms) cycle
        ri = uf_find(parent, i)
        rj = uf_find(parent, j)
        if (ri < rj) then
          parent(rj) = ri
        else if (rj < ri) then
          parent(ri) = rj
        end if
      end do
    end do

    ! Assign class IDs in ascending order of smallest atom index
    allocate(root_to_cls(natoms), cls_cnt(natoms), info%atm_class(natoms))
    root_to_cls = 0
    cls_cnt = 0
    ncls = 0
    do i = 1, natoms
      ri = uf_find(parent, i)
      if (root_to_cls(ri) == 0) then
        ncls = ncls + 1
        root_to_cls(ri) = ncls
      end if
      cid = root_to_cls(ri)
      info%atm_class(i) = cid
      cls_cnt(cid) = cls_cnt(cid) + 1
    end do

    info%neqv_class = ncls
    max_sz = max(1, maxval(cls_cnt(1:ncls)))
    allocate(info%eqv_natm(ncls), info%eqv_idx(max_sz, ncls))
    info%eqv_natm = 0
    info%eqv_idx = 0

    ! Scanning i = 1..natoms fills each class strictly in ascending order!
    do i = 1, natoms
      cid = info%atm_class(i)
      info%eqv_natm(cid) = info%eqv_natm(cid) + 1
      info%eqv_idx(info%eqv_natm(cid), cid) = i
    end do

    deallocate(parent, root_to_cls, cls_cnt)
  end subroutine compute_equiv_atoms

  integer function uf_find(parent, x) result(root)
    integer, intent(inout) :: parent(:)
    integer, intent(in)    :: x
    integer :: curr, nxt

    root = x
    do while (parent(root) /= root)
      root = parent(root)
    end do
    curr = x
    do while (parent(curr) /= root)
      nxt = parent(curr)
      parent(curr) = root
      curr = nxt
    end do
  end function uf_find

end module symmetry


!===============================================================================
! EXTERNAL SUBROUTINES (callable directly without "use symmetry")
!===============================================================================

!-------------------------------------------------------------------------------
! Subroutine: sym_get_pg
!
! Purpose:
!   Determines the molecular point-group Schoenflies symbol (e.g. 'C1', 'C2v',
!   'D6h', 'Oh', 'Ih', 'D18h', 'Cinfv', 'Dinfh', 'Kh'). Callable directly from
!   any Fortran routine without "use symmetry".
!
! Arguments:
!   natoms  (in)  : Number of atoms (>= 1).
!   atnum   (in)  : Integer element/type tags of atoms, dimension(natoms).
!   coord   (in)  : Cartesian coordinates, dimension(3, natoms). Not modified.
!   tol     (in)  : Distance tolerance in the same length unit as coord.
!   pglabel (out) : Point-group Schoenflies symbol (assumed length; len >= 5
!                   holds every standard label up to n = 999, Cinfv, Dinfh).
!-------------------------------------------------------------------------------
subroutine sym_get_pg(natoms, atnum, coord, tol, pglabel)
  use symmetry, only: sym_wp, sym_info_t, sym_analyze, sym_free
  implicit none
  integer,          intent(in)  :: natoms
  integer,          intent(in)  :: atnum(natoms)
  real(sym_wp),     intent(in)  :: coord(3, natoms)
  real(sym_wp),     intent(in)  :: tol
  character(len=*), intent(out) :: pglabel

  type(sym_info_t) :: info
  integer :: ierr

  call sym_analyze(natoms, atnum, coord, tol, info, ierr)
  if (ierr /= 0) then
    pglabel = ' '
  else
    pglabel = trim(info%pg_label)
  end if
  call sym_free(info)
end subroutine sym_get_pg


!-------------------------------------------------------------------------------
! Subroutine: sym_get_pg_and_eqvatm
!
! Purpose:
!   Determines the molecular point group and partitions all atoms into
!   symmetry-equivalent classes (orbits under the verified closed point group).
!   Classes are ordered by their smallest atom index, and atom indices within
!   each class are sorted in ascending order. Callable directly from any
!   Fortran routine without "use symmetry".
!
! Arguments:
!   natoms    (in)  : Number of atoms (>= 1).
!   atnum     (in)  : Integer element/type tags of atoms, dimension(natoms).
!   coord     (in)  : Cartesian coordinates, dimension(3, natoms). Not modified.
!   tol       (in)  : Distance tolerance in the same length unit as coord.
!   pglabel   (out) : Point-group Schoenflies symbol (len >= 5 recommended).
!   nclass    (out) : Number of symmetry-equivalent atom classes.
!   classnatm (out) : classnatm(c) = number of atoms in class c, dim(natoms).
!   classidx  (out) : classidx(1:classnatm(c), c) = ascending atom indices in
!                     equivalence class c, dimension(natoms, natoms).
!-------------------------------------------------------------------------------
subroutine sym_get_pg_and_eqvatm(natoms, atnum, coord, tol, pglabel, &
                                 nclass, classnatm, classidx)
  use symmetry, only: sym_wp, sym_info_t, sym_analyze, sym_free
  implicit none
  integer,          intent(in)  :: natoms
  integer,          intent(in)  :: atnum(natoms)
  real(sym_wp),     intent(in)  :: coord(3, natoms)
  real(sym_wp),     intent(in)  :: tol
  character(len=*), intent(out) :: pglabel
  integer,          intent(out) :: nclass
  integer,          intent(out) :: classnatm(natoms)
  integer,          intent(out) :: classidx(natoms, natoms)

  type(sym_info_t) :: info
  integer :: ierr, ic, cnt

  classnatm = 0
  classidx = 0
  nclass = 0
  pglabel = ' '

  call sym_analyze(natoms, atnum, coord, tol, info, ierr)
  if (ierr /= 0) then
    call sym_free(info)
    return
  end if

  pglabel = trim(info%pg_label)
  nclass = info%neqv_class
  do ic = 1, nclass
    cnt = info%eqv_natm(ic)
    classnatm(ic) = cnt
    classidx(1:cnt, ic) = info%eqv_idx(1:cnt, ic)
  end do

  call sym_free(info)
end subroutine sym_get_pg_and_eqvatm


!!---------- Determine irreducible representation of orbitals (basis/coefficient-space approach)
subroutine det_orb_irrep
use defvar
use util
use symmetry
implicit real*8 (a-h,o-z)
character c200tmp*200,c2000tmp*2000,rangestr*60
character(len=4) :: st_lab
character(len=20) :: st_full_lab
logical :: selmask(nmo),comp_mask(nmo),engine_ready,ibasis_ok,use_Sbar,is_kh,is_abel_act
integer :: atnum(ncenter),orbarr(nmo)
real*8 :: coord(3,ncenter),geom_tol,pur_tol,last_pur_tol,st_pur,valtmp
type(sym_info_t) :: info_full,info_sub
real*8,allocatable :: orb_w(:,:),Sbar(:,:),Wa(:,:),Wb(:,:)
real*8,allocatable :: eff_R(:,:,:),eff_proj(:),eff_chi(:,:)
integer,allocatable :: eff_perm(:,:),sh_bstart(:),sh_nbas(:),sh_pstart(:),sh_map(:,:)
real*8,allocatable :: sh_sign(:,:)
character(len=4),allocatable :: eff_lab(:)
integer :: eff_nops,eff_nirrep,naorb,n_st_top,isel,iok,ierr,iabelian
logical :: has_sht(-5:5),car_uniform
integer :: bt_ref(21,2:5)
character(len=4) :: st_top_lab(3)
real*8 :: st_top_pct(3)
real*8,allocatable,save :: saved_pur(:)
character(len=200),save :: saved_fname=""
integer,save :: saved_nmo=0

!Precondition checks
if (.not.allocated(CObasa).or.nbasis<=0.or.nmo<=0) then
	write(*,"(/,a)") " Error: This function requires basis function and MO coefficient information (e.g. .fch, .mwfn, .molden, .gms)"
	return
end if
if (ifPBC>0) then
	write(*,"(/,a)") " Error: Periodic systems are not supported by this function!"
	return
end if
if (ibasmode/=0) then
	write(*,"(/,a)") " Error: Only GTO basis functions are supported by this function!"
	return
end if
if (.not.(allocated(shtype).and.allocated(shcen).and.allocated(shcon).and.allocated(primshexp).and.allocated(primshcoeff).and.allocated(bastype))) then
	write(*,"(/,a)") " Error: Shell basis function metadata is unavailable for the loaded file!"
	return
end if
if (.not.allocated(Sbas)) call genSbas_curr

call updatenelec
if (wfntype==0.or.wfntype==1.or.wfntype==2) call getHOMOidx

!Persist purity across re-entries to option 39 for the same wavefunction
if (filename/=saved_fname.or.nmo/=saved_nmo.or.(.not.allocated(saved_pur))) then
	if (allocated(saved_pur)) deallocate(saved_pur)
	allocate(saved_pur(nmo))
	saved_pur=-1D0
	saved_fname=filename
	saved_nmo=nmo
else if (.not.allocated(MOsym)) then
	saved_pur=-1D0
end if

naorb=count(MOtype==1)
if (naorb==0) naorb=nbasis
coord(1,:)=a(:)%x*b2a
coord(2,:)=a(:)%y*b2a
coord(3,:)=a(:)%z*b2a
atnum(:)=a(:)%index

geom_tol=0.01D0
iabelian=0
last_pur_tol=90D0
engine_ready=.false.
ibasis_ok=.true.
comp_mask=.false.
eff_nops=0
eff_nirrep=0

!Default orbital range: all occupied MOs for single-determinant, all MOs otherwise
if (wfntype==0.or.wfntype==1.or.wfntype==2) then
	selmask=(MOocc>1D-6)
	rangestr="All occupied MOs"
	if (count(selmask)==0) then
		selmask=.true.
		rangestr="All MOs"
	end if
else
	selmask=.true.
	rangestr="All MOs"
end if

call refresh_symmetry_group

do while(.true.)
	write(*,*)
	call menutitle("Determine Orbital Irreducible Representation",10,1)
	if (is_abel_act) then
		write(*,"(a,a,a,a,a,f9.5,' A  (tol=',f8.4,' A)')") " Active group: ",trim(get_act_pg()), &
		" (Abelian subgroup of ",trim(info_full%pg_label),"),  Max err:",get_act_err(),geom_tol
	else
		write(*,"(a,a,a,f9.5,' A  (tol=',f8.4,' A)')") " Active group: ",trim(get_act_pg()), &
		",  Max sym err:",get_act_err(),geom_tol
	end if
	write(*,*) "0 Return"
	write(*,*) "1 Show current irrep (and percentage purity) of orbitals in memory"
	write(*,*) "2 Determine irrep of orbitals by tolerance and show result"
	write(*,"(a,a,' (',i0,' orbitals)')") " 3 Choose range of orbitals to show/determine for options 1 and 2, current: ",trim(rangestr),count(selmask)
	write(*,*) "4 Show irrep of a specific orbital at different tolerances"
	write(*,"(a,f8.4,' A')") " 5 Set geometry tolerance for point-group detection, current:",geom_tol
	if (iabelian==0) then
		write(*,*) "6 Switch to largest Abelian subgroup (currently using full point group)"
	else
		write(*,*) "6 Switch to full point group (currently using largest Abelian subgroup)"
	end if
	write(*,*) "7 Export current orbital irrep table (with purity) to orbsym.txt"
	read(*,*,iostat=ierr) isel
	if (ierr<0) exit
	if (ierr>0) cycle

	if (isel==0) then
		exit

	else if (isel==1) then
		if (.not.allocated(MOsym)) then
			write(*,"(/,a)") " Note: Orbital irreps are not yet stored in memory. Please use option 2 first"
		else
			write(*,*)
			write(*,*) "Current orbital irreps in memory:"
			call print_irrep_table(6,.true.,90D0)
		end if

	else if (isel==2) then
		call prompt_purity_tol(pur_tol,iok)
		if (iok==0) cycle
		last_pur_tol=pur_tol
		call ensure_engine_ready
		if (.not.ibasis_ok) cycle
		call compute_orbitals_weights(selmask)
		write(*,*)
		write(*,"(a,a,a,f6.2,'%):')") " Determined orbital irreps under ",trim(get_act_pg())," (purity threshold =",pur_tol
		call print_irrep_table(6,.false.,pur_tol)
		call report_state_irrep(6,pur_tol)
		write(*,*)
		write(*,*) "Refresh the determined irreps into memory? (y/n)"
		read(*,*,iostat=ierr) c200tmp
		if (ierr==0.and.(c200tmp(1:1)=='y'.or.c200tmp(1:1)=='Y')) then
			call store_irrep_range(selmask,pur_tol)
			write(*,"(a,i0,a)") " Done! Irreps of ",count(selmask)," selected orbitals have been updated in memory"
		end if

	else if (isel==3) then
		call select_orbital_range

	else if (isel==4) then
		call inspect_single_orbital

	else if (isel==5) then
		write(*,*)
		write(*,"(a,f9.5,' A, point group: ',a)") " Current geometry tolerance:",geom_tol,trim(info_full%pg_label)
		write(*,*) "Input geometry tolerance in Angstrom, or choose a preset:"
		write(*,*) "  1: Tight (0.002 A)   2: Normal (0.01 A)   3: Loose (0.05 A)   4: Very loose (0.2 A)"
		write(*,*) "  (Or input a positive floating-point value directly, e.g. 0.03)"
		read(*,*,iostat=ierr) valtmp
		if (ierr==0.and.abs(valtmp)<1D-12) then
			cycle
		else if (ierr/=0.or.valtmp<=0D0) then
			write(*,*) "Invalid input, tolerance unchanged"
		else
			if (abs(valtmp-1D0)<1D-12) then
				geom_tol=0.002D0
			else if (abs(valtmp-2D0)<1D-12) then
				geom_tol=0.01D0
			else if (abs(valtmp-3D0)<1D-12) then
				geom_tol=0.05D0
			else if (abs(valtmp-4D0)<1D-12) then
				geom_tol=0.2D0
			else
				geom_tol=valtmp
			end if
			call refresh_symmetry_group
		end if

	else if (isel==6) then
		iabelian=1-iabelian
		call refresh_symmetry_group
		if (iabelian==1.and.(.not.is_abel_act)) then
			write(*,"(a,a,a)") " Note: ",trim(info_full%pg_label)," is already an Abelian group with 1D real irreps"
		end if

	else if (isel==7) then
		if (engine_ready.and.all(.not.selmask.or.comp_mask)) then
			open(10,file="orbsym.txt",status="replace")
			write(10,"(a,a,'  (Max sym err =',f9.5,' A, geom tol =',f8.4,' A)')") &
			"Active group: ",trim(get_act_pg()),get_act_err(),geom_tol
			write(10,"(a,f6.2,'%')") "Purity threshold: ",last_pur_tol
			write(10,*)
			call print_irrep_table(10,.false.,last_pur_tol)
			call report_state_irrep(10,last_pur_tol)
			close(10)
			write(*,*) "Done! Orbital irrep table has been exported to orbsym.txt in current folder"
		else if (allocated(MOsym)) then
			open(10,file="orbsym.txt",status="replace")
			write(10,"(a,a)") "Orbital irreps stored in memory (Active group: ",trim(get_act_pg())//")"
			write(10,*)
			call print_irrep_table(10,.true.,90D0)
			close(10)
			write(*,*) "Done! Current orbital irreps in memory have been exported to orbsym.txt"
		else
			write(*,"(/,a)") " Note: Please run option 2 first to determine orbital irreps before exporting"
		end if
	end if
end do

call cleanup_sym_engine
call sym_free(info_full)
call sym_free(info_sub)
return

contains

character(len=5) function get_act_pg()
	if (is_abel_act) then
		get_act_pg=info_sub%pg_label
	else
		get_act_pg=info_full%pg_label
	end if
end function

real*8 function get_act_err()
	if (is_abel_act) then
		get_act_err=info_sub%max_sym_err
	else
		get_act_err=info_full%max_sym_err
	end if
end function

subroutine refresh_symmetry_group
	integer :: ierr_s
	call cleanup_sym_engine
	call sym_free(info_full)
	call sym_free(info_sub)
	call sym_analyze(ncenter,atnum,coord,geom_tol,info_full,ierr_s)
	is_abel_act=.false.
	if (iabelian==1) then
		call sym_get_abelian_subgroup(info_full,atnum,coord,info_sub)
		if (trim(info_sub%pg_label)/=trim(info_full%pg_label)) is_abel_act=.true.
	end if
	engine_ready=.false.
	ibasis_ok=.true.
	comp_mask=.false.
end subroutine

subroutine cleanup_sym_engine
	if (allocated(orb_w)) deallocate(orb_w)
	if (allocated(Sbar)) deallocate(Sbar)
	if (allocated(Wa)) deallocate(Wa)
	if (allocated(Wb)) deallocate(Wb)
	if (allocated(eff_R)) deallocate(eff_R)
	if (allocated(eff_proj)) deallocate(eff_proj)
	if (allocated(eff_chi)) deallocate(eff_chi)
	if (allocated(eff_perm)) deallocate(eff_perm)
	if (allocated(eff_lab)) deallocate(eff_lab)
	if (allocated(sh_bstart)) deallocate(sh_bstart)
	if (allocated(sh_nbas)) deallocate(sh_nbas)
	if (allocated(sh_pstart)) deallocate(sh_pstart)
	if (allocated(sh_map)) deallocate(sh_map)
	if (allocated(sh_sign)) deallocate(sh_sign)
	eff_nops=0
	eff_nirrep=0
end subroutine

subroutine ensure_engine_ready
	if (engine_ready) return
	if (is_abel_act) then
		call init_sym_engine(info_sub)
	else
		call init_sym_engine(info_full)
	end if
end subroutine

subroutine init_sym_engine(info_act)
	type(sym_info_t),intent(in) :: info_act
	integer :: ish,nbas_chk

	call cleanup_sym_engine
	ibasis_ok=.true.
	call build_eff_group(info_act)

	allocate(sh_bstart(nshell),sh_nbas(nshell),sh_pstart(nshell))
	nbas_chk=0
	sh_pstart(1)=1
	do ish=1,nshell
		sh_bstart(ish)=nbas_chk+1
		sh_nbas(ish)=shtype2nbas(shtype(ish))
		nbas_chk=nbas_chk+sh_nbas(ish)
		if (ish<nshell) sh_pstart(ish+1)=sh_pstart(ish)+shcon(ish)
	end do
	if (nbas_chk/=nbasis) then
		write(*,"(/,a)") " Error: Basis shell count does not match nbasis!"
		ibasis_ok=.false.
		return
	end if

	call scan_shell_types(has_sht,bt_ref,car_uniform)
	call build_shell_maps(ibasis_ok)
	if (.not.ibasis_ok) return

	use_Sbar=(info_act%max_sym_err>1D-6.and.(.not.is_kh).and.eff_nops>1)
	if (use_Sbar) then
		allocate(Sbar(nbasis,nbasis))
		call build_Sbar
		allocate(Wa(nbasis,size(CObasa,2)))
		Wa=matmul_blas(Sbar,CObasa,nbasis,size(CObasa,2),0,0)
		if (allocated(CObasb)) then
			allocate(Wb(nbasis,size(CObasb,2)))
			Wb=matmul_blas(Sbar,CObasb,nbasis,size(CObasb,2),0,0)
		end if
	else
		allocate(Wa(nbasis,size(CObasa,2)))
		Wa=matmul_blas(Sbas,CObasa,nbasis,size(CObasa,2),0,0)
		if (allocated(CObasb)) then
			allocate(Wb(nbasis,size(CObasb,2)))
			Wb=matmul_blas(Sbas,CObasb,nbasis,size(CObasb,2),0,0)
		end if
	end if

	allocate(orb_w(eff_nirrep,nmo))
	orb_w=0D0
	comp_mask=.false.
	engine_ready=.true.
end subroutine

subroutine build_eff_group(info_act)
	type(sym_info_t),intent(in) :: info_act
	integer :: g,ir,k,m,a_i,b_i,n_ord,nrot_kh,nleb
	real*8 :: ez(3),ey(3),R_sv0(3,3),ang,w_th(8),th
	real*8 :: lx(74),ly(74),lz(74),lw(74),nvec(3),R_tmp(3,3),chi_l,w_ab
	character(len=4),parameter :: lin_g(8)=(/ "SGg+","SGg-","PIg ","DLg ","PHg ","GMg ","Hg  ","Ig  " /)
	character(len=4),parameter :: lin_u(8)=(/ "SGu+","SGu-","PIu ","DLu ","PHu ","GMu ","Hu  ","Iu  " /)
	character(len=4),parameter :: lin_c(8)=(/ "SG+ ","SG- ","PI  ","DL  ","PH  ","GM  ","H   ","I   " /)
	character(len=4),parameter :: kh_g(7)=(/ "Sg  ","Pg  ","Dg  ","Fg  ","Gg  ","Hg  ","Ig  " /)
	character(len=4),parameter :: kh_u(7)=(/ "Su  ","Pu  ","Du  ","Fu  ","Gu  ","Hu  ","Iu  " /)

	is_kh=.false.
	if (info_act%group_order>0) then
		eff_nops=info_act%nops
		eff_nirrep=info_act%chartab%nirrep
		allocate(eff_R(3,3,eff_nops),eff_perm(ncenter,eff_nops))
		allocate(eff_lab(eff_nirrep),eff_proj(eff_nirrep),eff_chi(eff_nirrep,eff_nops))
		do g=1,eff_nops
			eff_R(:,:,g)=info_act%ops(g)%R
			eff_perm(:,g)=info_act%ops(g)%perm(:)
			do ir=1,eff_nirrep
				eff_chi(ir,g)=info_act%chartab%chi(ir,info_act%ops(g)%class_id)
			end do
		end do
		do ir=1,eff_nirrep
			eff_lab(ir)=adjustl(info_act%chartab%irrep_label(ir))
			eff_proj(ir)=info_act%chartab%proj_factor(ir)
		end do
	else if (info_act%pg_family==PG_FAM_CINFV.or.info_act%pg_family==PG_FAM_DINFH) then
		n_ord=13 !Exact C13v (or C13v x Ci) avoids aliasing up to |Lambda|=6
		ez=info_act%axes(:,3)
		ey=info_act%axes(:,2)
		R_sv0=sym_reflmat_normal(ey)
		if (info_act%pg_family==PG_FAM_CINFV) then
			eff_nops=2*n_ord
			eff_nirrep=8
		else
			eff_nops=4*n_ord
			eff_nirrep=16
		end if
		allocate(eff_R(3,3,eff_nops),eff_perm(ncenter,eff_nops))
		allocate(eff_lab(eff_nirrep),eff_proj(eff_nirrep),eff_chi(eff_nirrep,eff_nops))
		eff_chi=0D0
		do k=1,n_ord
			ang=2D0*pi*dble(k-1)/dble(n_ord)
			eff_R(:,:,k)=sym_rotmat_axis(ez,ang)
			eff_R(:,:,n_ord+k)=matmul(eff_R(:,:,k),R_sv0)
			do ir=1,ncenter
				eff_perm(ir,k)=ir
				eff_perm(ir,n_ord+k)=ir
			end do
		end do
		if (info_act%pg_family==PG_FAM_CINFV) then
			eff_lab=lin_c
			eff_proj(1:2)=1D0/dble(eff_nops)
			eff_proj(3:8)=2D0/dble(eff_nops)
			eff_chi(1,1:eff_nops)=1D0
			eff_chi(2,1:n_ord)=1D0
			eff_chi(2,n_ord+1:eff_nops)=-1D0
			do m=1,6
				do k=1,n_ord
					ang=2D0*pi*dble(m*(k-1))/dble(n_ord)
					eff_chi(2+m,k)=2D0*cos(ang)
				end do
			end do
		else
			do k=1,2*n_ord
				eff_R(:,:,2*n_ord+k)=-eff_R(:,:,k)
				eff_perm(:,2*n_ord+k)=info_act%ops(2)%perm(:)
			end do
			eff_lab(1:8)=lin_g
			eff_lab(9:16)=lin_u
			eff_proj(1:2)=1D0/dble(eff_nops)
			eff_proj(3:8)=2D0/dble(eff_nops)
			eff_proj(9:10)=1D0/dble(eff_nops)
			eff_proj(11:16)=2D0/dble(eff_nops)
			eff_chi(1,1:2*n_ord)=1D0
			eff_chi(2,1:n_ord)=1D0
			eff_chi(2,n_ord+1:2*n_ord)=-1D0
			do m=1,6
				do k=1,n_ord
					ang=2D0*pi*dble(m*(k-1))/dble(n_ord)
					eff_chi(2+m,k)=2D0*cos(ang)
				end do
			end do
			eff_chi(1:8,2*n_ord+1:eff_nops)=eff_chi(1:8,1:2*n_ord)
			eff_chi(9:16,1:2*n_ord)=eff_chi(1:8,1:2*n_ord)
			eff_chi(9:16,2*n_ord+1:eff_nops)=-eff_chi(1:8,1:2*n_ord)
		end if
	else !PG_FAM_KH (single atom)
		is_kh=.true.
		call LD0074(lx,ly,lz,lw,nleb)
		lw=lw/sum(lw)
		nrot_kh=74*8
		eff_nops=2*nrot_kh
		eff_nirrep=14
		allocate(eff_R(3,3,eff_nops),eff_perm(ncenter,eff_nops))
		allocate(eff_lab(eff_nirrep),eff_proj(eff_nirrep),eff_chi(eff_nirrep,eff_nops))
		eff_lab(1:7)=kh_g
		eff_lab(8:14)=kh_u
		do k=0,6
			eff_proj(1+k)=0.5D0*dble(2*k+1)
			eff_proj(8+k)=0.5D0*dble(2*k+1)
		end do
		do b_i=1,8
			th=(dble(b_i)-0.5D0)*pi/8D0
			w_th(b_i)=(1D0-cos(th))/8D0
		end do
		w_th=w_th/sum(w_th)
		g=0
		do a_i=1,74
			nvec=(/ lx(a_i),ly(a_i),lz(a_i) /)
			do b_i=1,8
				g=g+1
				th=(dble(b_i)-0.5D0)*pi/8D0
				R_tmp=sym_rotmat_axis(nvec,th)
				eff_R(:,:,g)=R_tmp
				eff_R(:,:,nrot_kh+g)=-R_tmp
				eff_perm(:,g)=1
				eff_perm(:,nrot_kh+g)=1
				w_ab=lw(a_i)*w_th(b_i)
				do k=0,6
					chi_l=sin((dble(k)+0.5D0)*th)/sin(0.5D0*th)
					eff_chi(1+k,g)=w_ab*chi_l
					eff_chi(1+k,nrot_kh+g)=w_ab*chi_l
					eff_chi(8+k,g)=w_ab*chi_l
					eff_chi(8+k,nrot_kh+g)=-w_ab*chi_l
				end do
			end do
		end do
	end if
end subroutine

subroutine build_shell_maps(ok)
	logical,intent(out) :: ok
	integer :: g,ish,jsh,iatm,jatm
	integer,allocatable :: pair_done(:,:),pair_map(:,:)
	real*8,allocatable :: pair_sgn(:,:)
	logical :: matched,used_j(nshell)
	real*8 :: nrm_i,nrm_j,sgn_t,ediff,cdiff1,cdiff2

	ok=.true.
	allocate(sh_map(nshell,eff_nops),sh_sign(nshell,eff_nops))
	allocate(pair_done(ncenter,ncenter),pair_map(nshell,ncenter),pair_sgn(nshell,ncenter))
	pair_done=0
	pair_map=0
	pair_sgn=1D0

	do g=1,eff_nops
		do iatm=1,ncenter
			jatm=eff_perm(iatm,g)
			if (iatm/=jatm.and.pair_done(iatm,jatm)==0) then
				if (count(shcen==iatm)/=count(shcen==jatm)) then
					write(*,"(/,a,i0,a,i0,a)") " Error: Basis shells on symmetry-equivalent atoms ",iatm," and ",jatm," do not match!"
					write(*,"(a)") " The basis/coefficient-space method requires identical basis sets on equivalent atoms"
					write(*,"(a)") " Tip: Try tightening geometry tolerance (option 5) or switching subgroup (option 6)"
					ok=.false.
					deallocate(pair_done,pair_map,pair_sgn)
					return
				end if
				used_j=.false.
				do ish=1,nshell
					if (shcen(ish)/=iatm) cycle
					matched=.false.
					nrm_i=sqrt(sum(primshcoeff(sh_pstart(ish):sh_pstart(ish)+shcon(ish)-1)**2))
					do jsh=1,nshell
						if (shcen(jsh)/=jatm.or.used_j(jsh)) cycle
						if (shtype(jsh)/=shtype(ish).or.shcon(jsh)/=shcon(ish)) cycle
						ediff=maxval(abs(primshexp(sh_pstart(ish):sh_pstart(ish)+shcon(ish)-1)- &
						                 primshexp(sh_pstart(jsh):sh_pstart(jsh)+shcon(jsh)-1))/ &
						             max(1D0,abs(primshexp(sh_pstart(ish):sh_pstart(ish)+shcon(ish)-1))))
						if (ediff>1D-4) cycle
						nrm_j=sqrt(sum(primshcoeff(sh_pstart(jsh):sh_pstart(jsh)+shcon(jsh)-1)**2))
						if (nrm_i<1D-12.or.nrm_j<1D-12) cycle
						cdiff1=maxval(abs(primshcoeff(sh_pstart(ish):sh_pstart(ish)+shcon(ish)-1)/nrm_i- &
						                  primshcoeff(sh_pstart(jsh):sh_pstart(jsh)+shcon(jsh)-1)/nrm_j))
						cdiff2=maxval(abs(primshcoeff(sh_pstart(ish):sh_pstart(ish)+shcon(ish)-1)/nrm_i+ &
						                  primshcoeff(sh_pstart(jsh):sh_pstart(jsh)+shcon(jsh)-1)/nrm_j))
						if (min(cdiff1,cdiff2)>1D-4) cycle
						sgn_t=1D0
						if (cdiff2<cdiff1) sgn_t=-1D0
						pair_map(ish,jatm)=jsh
						pair_sgn(ish,jatm)=sgn_t
						used_j(jsh)=.true.
						matched=.true.
						exit
					end do
					if (.not.matched) then
						write(*,"(/,a,i0,a,i0,a)") " Error: Basis shells on symmetry-equivalent atoms ",iatm," and ",jatm," do not match!"
						write(*,"(a)") " The basis/coefficient-space method requires identical basis sets on equivalent atoms"
						write(*,"(a)") " Tip: Try tightening geometry tolerance (option 5) or switching subgroup (option 6)"
						ok=.false.
						deallocate(pair_done,pair_map,pair_sgn)
						return
					end if
				end do
				pair_done(iatm,jatm)=1
			end if
		end do
		do ish=1,nshell
			iatm=shcen(ish)
			jatm=eff_perm(iatm,g)
			if (iatm==jatm) then
				sh_map(ish,g)=ish
				sh_sign(ish,g)=1D0
			else
				sh_map(ish,g)=pair_map(ish,jatm)
				sh_sign(ish,g)=pair_sgn(ish,jatm)
			end if
		end do
	end do
	deallocate(pair_done,pair_map,pair_sgn)
end subroutine

subroutine build_shell_rot_mats(Rmat,Tsh)
	real*8,intent(in) :: Rmat(3,3)
	real*8,intent(out) :: Tsh(21,21,-5:5)
	real*8,save :: conv5d6d(6,5),conv7f10f(10,7),conv9g15g(15,9),conv11h21h(21,11)
	real*8,save :: S2c(6,6),S3c(10,10),S4c(15,15),S5c(21,21)
	logical,save :: tables_inited=.false.
	integer,parameter :: s2f_d(6)=(/ 5,6,7,8,9,10 /)
	integer,parameter :: s2f_f(10)=(/ 11,12,13,17,14,15,18,19,16,20 /)
	integer,parameter :: s2f_g(15)=(/ 21,22,23,24,25,26,27,28,29,30,31,32,33,34,35 /)
	integer,parameter :: s2f_h(21)=(/ 36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56 /)
	real*8 :: Ttmp(21,21)
	integer :: st,nb

	if (.not.tables_inited) then
		call gensphcartab(1,conv5d6d,conv7f10f,conv9g15g,conv11h21h)
		call build_Scar(6,s2f_d,S2c)
		call build_Scar(10,s2f_f,S3c)
		call build_Scar(15,s2f_g,S4c)
		call build_Scar(21,s2f_h,S5c)
		tables_inited=.true.
	end if

	Tsh=0D0
	Tsh(1,1,0)=1D0
	if (has_sht(1)) Tsh(1:3,1:3,1)=Rmat
	if (has_sht(-2)) then
		call build_Tcar(Rmat,6,s2f_d,s2f_d,Ttmp(1:6,1:6))
		Tsh(1:5,1:5,-2)=matmul(transpose(conv5d6d),matmul(S2c,matmul(Ttmp(1:6,1:6),conv5d6d)))
	end if
	if (has_sht(-3)) then
		call build_Tcar(Rmat,10,s2f_f,s2f_f,Ttmp(1:10,1:10))
		Tsh(1:7,1:7,-3)=matmul(transpose(conv7f10f),matmul(S3c,matmul(Ttmp(1:10,1:10),conv7f10f)))
	end if
	if (has_sht(-4)) then
		call build_Tcar(Rmat,15,s2f_g,s2f_g,Ttmp(1:15,1:15))
		Tsh(1:9,1:9,-4)=matmul(transpose(conv9g15g),matmul(S4c,matmul(Ttmp(1:15,1:15),conv9g15g)))
	end if
	if (has_sht(-5)) then
		call build_Tcar(Rmat,21,s2f_h,s2f_h,Ttmp(1:21,1:21))
		Tsh(1:11,1:11,-5)=matmul(transpose(conv11h21h),matmul(S5c,matmul(Ttmp(1:21,1:21),conv11h21h)))
	end if
	if (car_uniform) then
		do st=2,5
			if (has_sht(st)) then
				nb=shtype2nbas(st)
				call build_Tcar(Rmat,nb,bt_ref(1:nb,st),bt_ref(1:nb,st),Tsh(1:nb,1:nb,st))
			end if
		end do
	end if
end subroutine

subroutine scan_shell_types(has_sht,bt_ref,car_uniform)
	logical,intent(out) :: has_sht(-5:5),car_uniform
	integer,intent(out) :: bt_ref(21,2:5)
	integer :: ish,st,nb,ib
	has_sht=.false.
	bt_ref=0
	car_uniform=.true.
	do ish=1,nshell
		st=shtype(ish)
		has_sht(st)=.true.
		if (st>=2) then
			nb=sh_nbas(ish)
			ib=sh_bstart(ish)
			if (bt_ref(1,st)==0) then
				bt_ref(1:nb,st)=bastype(ib:ib+nb-1)
			else if (any(bt_ref(1:nb,st)/=bastype(ib:ib+nb-1))) then
				car_uniform=.false.
			end if
		end if
	end do
end subroutine

real*8 function cart_eta(ix,iy,iz)
	integer,intent(in) :: ix,iy,iz
	real*8,parameter :: oddf(0:5)=(/ 1D0,1D0,3D0,15D0,105D0,945D0 /)
	cart_eta=1D0/sqrt(oddf(ix)*oddf(iy)*oddf(iz))
end function

subroutine build_Scar(ncar,bt,Smat)
	integer,intent(in) :: ncar,bt(ncar)
	real*8,intent(out) :: Smat(ncar,ncar)
	real*8,parameter :: oddf(0:5)=(/ 1D0,1D0,3D0,15D0,105D0,945D0 /)
	integer :: i_idx,j_idx,mx,my,mz,lx,ly,lz
	Smat=0D0
	do i_idx=1,ncar
		mx=type2ix(bt(i_idx));my=type2iy(bt(i_idx));mz=type2iz(bt(i_idx))
		do j_idx=1,ncar
			lx=type2ix(bt(j_idx));ly=type2iy(bt(j_idx));lz=type2iz(bt(j_idx))
			if (mod(mx+lx,2)/=0.or.mod(my+ly,2)/=0.or.mod(mz+lz,2)/=0) cycle
			Smat(i_idx,j_idx)=cart_eta(mx,my,mz)*cart_eta(lx,ly,lz)* &
			                  oddf((mx+lx)/2)*oddf((my+ly)/2)*oddf((mz+lz)/2)
		end do
	end do
end subroutine

subroutine build_Tcar(Rmat,ncar,bt_src,bt_dst,Tmat)
	real*8,intent(in) :: Rmat(3,3)
	integer,intent(in) :: ncar,bt_src(ncar),bt_dst(ncar)
	real*8,intent(out) :: Tmat(ncar,ncar)
	real*8 :: poly(0:5,0:5,0:5),pnew(0:5,0:5,0:5)
	integer :: i_idx,j_idx,k,lx,ly,lz,mx,my,mz,deg
	Tmat=0D0
	do j_idx=1,ncar
		lx=type2ix(bt_src(j_idx));ly=type2iy(bt_src(j_idx));lz=type2iz(bt_src(j_idx))
		poly=0D0
		poly(0,0,0)=1D0
		deg=0
		do k=1,lx
			call mul_lin_poly(poly,deg,Rmat(1,1),Rmat(2,1),Rmat(3,1),pnew)
			poly=pnew;deg=deg+1
		end do
		do k=1,ly
			call mul_lin_poly(poly,deg,Rmat(1,2),Rmat(2,2),Rmat(3,2),pnew)
			poly=pnew;deg=deg+1
		end do
		do k=1,lz
			call mul_lin_poly(poly,deg,Rmat(1,3),Rmat(2,3),Rmat(3,3),pnew)
			poly=pnew;deg=deg+1
		end do
		do i_idx=1,ncar
			mx=type2ix(bt_dst(i_idx));my=type2iy(bt_dst(i_idx));mz=type2iz(bt_dst(i_idx))
			Tmat(i_idx,j_idx)=(cart_eta(lx,ly,lz)/cart_eta(mx,my,mz))*poly(mx,my,mz)
		end do
	end do
end subroutine

subroutine mul_lin_poly(pin,deg,cx,cy,cz,pout)
	real*8,intent(in) :: pin(0:5,0:5,0:5),cx,cy,cz
	integer,intent(in) :: deg
	real*8,intent(out) :: pout(0:5,0:5,0:5)
	integer :: ix,iy,iz
	pout=0D0
	do ix=0,deg
		do iy=0,deg-ix
			iz=deg-ix-iy
			if (abs(pin(ix,iy,iz))<1D-30) cycle
			pout(ix+1,iy,iz)=pout(ix+1,iy,iz)+cx*pin(ix,iy,iz)
			pout(ix,iy+1,iz)=pout(ix,iy+1,iz)+cy*pin(ix,iy,iz)
			pout(ix,iy,iz+1)=pout(ix,iy,iz+1)+cz*pin(ix,iy,iz)
		end do
	end do
end subroutine

subroutine apply_U_mat(g,Cin,UCout,ncol)
	integer,intent(in) :: g,ncol
	real*8,intent(in) :: Cin(nbasis,ncol)
	real*8,intent(out) :: UCout(nbasis,ncol)
	integer :: ish,jsh,st,nb,is,js
	real*8 :: Tsh(21,21,-5:5),Tvar(21,21),sgn

	call build_shell_rot_mats(eff_R(:,:,g),Tsh)
	UCout=0D0
	do ish=1,nshell
		jsh=sh_map(ish,g)
		sgn=sh_sign(ish,g)
		st=shtype(ish)
		nb=sh_nbas(ish)
		is=sh_bstart(ish)
		js=sh_bstart(jsh)
		if (st==0) then
			UCout(js,1:ncol)=sgn*Cin(is,1:ncol)
		else if (st<=1.or.car_uniform) then
			UCout(js:js+nb-1,1:ncol)=sgn*matmul(Tsh(1:nb,1:nb,st),Cin(is:is+nb-1,1:ncol))
		else
			call build_Tcar(eff_R(:,:,g),nb,bastype(is:is+nb-1),bastype(js:js+nb-1),Tvar(1:nb,1:nb))
			UCout(js:js+nb-1,1:ncol)=sgn*matmul(Tvar(1:nb,1:nb),Cin(is:is+nb-1,1:ncol))
		end if
	end do
end subroutine

subroutine build_Sbar
	integer :: g,ish,jsh,ip,jp,ni,nj,is,js,ips,jps,sti,stj
	real*8 :: Tsh(21,21,-5:5),Ti(21,21),Tj(21,21),blk(21,21),tmpblk(21,21),fac,sgn

	Sbar=0D0
	fac=1D0/dble(eff_nops)
	do g=1,eff_nops
		call build_shell_rot_mats(eff_R(:,:,g),Tsh)
		!$OMP PARALLEL DO SHARED(Sbar,Sbas,eff_R,sh_map,sh_sign,sh_bstart,sh_nbas,shtype,bastype,Tsh,car_uniform,fac,g,nshell) &
		!$OMP PRIVATE(ish,jsh,ip,jp,ni,nj,is,js,ips,jps,sti,stj,Ti,Tj,blk,tmpblk,sgn) schedule(dynamic) NUM_THREADS(nthreads)
		do ish=1,nshell
			ip=sh_map(ish,g)
			ni=sh_nbas(ish)
			is=sh_bstart(ish)
			ips=sh_bstart(ip)
			sti=shtype(ish)
			if (car_uniform.or.sti<=1) then
				Ti(1:ni,1:ni)=Tsh(1:ni,1:ni,sti)
			else
				call build_Tcar(eff_R(:,:,g),ni,bastype(is:is+ni-1),bastype(ips:ips+ni-1),Ti(1:ni,1:ni))
			end if
			do jsh=ish,nshell
				jp=sh_map(jsh,g)
				nj=sh_nbas(jsh)
				js=sh_bstart(jsh)
				jps=sh_bstart(jp)
				stj=shtype(jsh)
				if (car_uniform.or.stj<=1) then
					Tj(1:nj,1:nj)=Tsh(1:nj,1:nj,stj)
				else
					call build_Tcar(eff_R(:,:,g),nj,bastype(js:js+nj-1),bastype(jps:jps+nj-1),Tj(1:nj,1:nj))
				end if
				sgn=fac*sh_sign(ish,g)*sh_sign(jsh,g)
				tmpblk(1:ni,1:nj)=matmul(Sbas(ips:ips+ni-1,jps:jps+nj-1),Tj(1:nj,1:nj))
				blk(1:ni,1:nj)=sgn*matmul(transpose(Ti(1:ni,1:ni)),tmpblk(1:ni,1:nj))
				Sbar(is:is+ni-1,js:js+nj-1)=Sbar(is:is+ni-1,js:js+nj-1)+blk(1:ni,1:nj)
			end do
		end do
		!$OMP END PARALLEL DO
	end do
	do ish=1,nshell
		do jsh=ish+1,nshell
			Sbar(sh_bstart(jsh):sh_bstart(jsh)+sh_nbas(jsh)-1,sh_bstart(ish):sh_bstart(ish)+sh_nbas(ish)-1)= &
			transpose(Sbar(sh_bstart(ish):sh_bstart(ish)+sh_nbas(ish)-1,sh_bstart(jsh):sh_bstart(jsh)+sh_nbas(jsh)-1))
		end do
	end do
end subroutine

subroutine compute_orbitals_weights(req_mask)
	logical,intent(in) :: req_mask(nmo)
	logical :: todo(nmo)
	integer :: nsel_a,nsel_b,i_m
	todo=req_mask.and.(.not.comp_mask)
	if (.not.any(todo)) return
	nsel_a=0;nsel_b=0
	do i_m=1,nmo
		if (.not.todo(i_m)) cycle
		if (MOtype(i_m)==2) then
			nsel_b=nsel_b+1
		else
			nsel_a=nsel_a+1
		end if
	end do
	if (nsel_a>0) call compute_spin_batch(todo,0,nsel_a)
	if (nsel_b>0.and.allocated(CObasb)) call compute_spin_batch(todo,2,nsel_b)
	do i_m=1,nmo
		if (todo(i_m)) then
			where (abs(orb_w(:,i_m))<1D-10) orb_w(:,i_m)=0D0
			comp_mask(i_m)=.true.
		end if
	end do
end subroutine

subroutine compute_spin_batch(todo,ispin,nsel)
	logical,intent(in) :: todo(nmo)
	integer,intent(in) :: ispin,nsel
	integer :: k,i_m,g,ir,icol
	integer,allocatable :: idx(:)
	real*8,allocatable :: Cin(:,:),Win(:,:),UC(:,:),onrm(:)
	real*8 :: dval
	allocate(idx(nsel),Cin(nbasis,nsel),Win(nbasis,nsel),UC(nbasis,nsel),onrm(nsel))
	k=0
	do i_m=1,nmo
		if (.not.todo(i_m)) cycle
		if (ispin==2.and.MOtype(i_m)/=2) cycle
		if (ispin/=2.and.MOtype(i_m)==2) cycle
		k=k+1
		idx(k)=i_m
		if (ispin==2) then
			icol=i_m-naorb
			Cin(:,k)=CObasb(:,icol)
			Win(:,k)=Wb(:,icol)
		else
			Cin(:,k)=CObasa(:,i_m)
			Win(:,k)=Wa(:,i_m)
		end if
		onrm(k)=dot_product(Cin(:,k),Win(:,k))
		orb_w(:,i_m)=0D0
	end do
	do g=1,eff_nops
		call apply_U_mat(g,Cin,UC,nsel)
		do k=1,nsel
			if (onrm(k)<=1D-10) cycle
			dval=dot_product(Win(:,k),UC(:,k))/onrm(k)
			do ir=1,eff_nirrep
				orb_w(ir,idx(k))=orb_w(ir,idx(k))+eff_proj(ir)*eff_chi(ir,g)*dval
			end do
		end do
	end do
	deallocate(idx,Cin,Win,UC,onrm)
end subroutine

subroutine get_dom_irrep(iorb,pur_thr,lab,pct,ir_best)
	integer,intent(in) :: iorb
	real*8,intent(in) :: pur_thr
	character(len=4),intent(out) :: lab
	real*8,intent(out) :: pct
	integer,intent(out) :: ir_best
	real*8 :: wsum
	wsum=sum(max(orb_w(:,iorb),0D0))
	if (wsum<=1D-8) then
		lab="?"
		pct=0D0
		ir_best=1
		return
	end if
	ir_best=maxloc(orb_w(:,iorb),dim=1)
	pct=100D0*max(orb_w(ir_best,iorb),0D0)/wsum
	if (pct+1D-6>=pur_thr) then
		lab=eff_lab(ir_best)
	else
		lab="?"
	end if
end subroutine

subroutine print_irrep_table(iunit,from_mem,pur_thr)
	integer,intent(in) :: iunit
	logical,intent(in) :: from_mem
	real*8,intent(in) :: pur_thr
	integer :: i_m,ir,ir_best,ir2,cnt_a(max(eff_nirrep,1)+1),cnt_b(max(eff_nirrep,1)+1),nsym_mem
	character(len=4) :: lab,symlab_mem(nmo)
	character(len=6) :: purstr,pct2str
	character(len=8) :: occstr
	character(len=11) :: enestr
	character(len=12) :: orbstr
	character(len=40) :: extrastr
	real*8 :: pct,pct2,wsum,ene_ev
	integer :: cnt_mem_a(nmo),cnt_mem_b(nmo)
	logical :: has_beta

	has_beta=any(selmask.and.MOtype==2)
	if (has_beta) then
		write(iunit,"(1x,a12,2x,a11,2x,a8,3x,a4,2x,a5,2x,a6,2x,a)") &
		"   Orb(beta)","    Ene(eV)","   Occ  ","Type","Irrep","Purity","Details"
		write(iunit,"(1x,a)") repeat("-",77)
	else
		write(iunit,"(1x,a6,2x,a11,2x,a8,3x,a4,2x,a5,2x,a6,2x,a)") &
		"   Orb","    Ene(eV)","   Occ  ","Type","Irrep","Purity","Details"
		write(iunit,"(1x,a)") repeat("-",71)
	end if
	cnt_a=0;cnt_b=0;nsym_mem=0;cnt_mem_a=0;cnt_mem_b=0

	do i_m=1,nmo
		if (.not.selmask(i_m)) cycle
		extrastr=" "
		if (from_mem) then
			lab=MOsym(i_m)
			if (lab==" ") lab="?"
			if (saved_pur(i_m)>=0D0) then
				write(purstr,"(f5.1,'%')") saved_pur(i_m)
			else
				purstr="   N/A"
			end if
			call accum_mem_count(lab,MOtype(i_m),nsym_mem,symlab_mem,cnt_mem_a,cnt_mem_b)
		else
			call get_dom_irrep(i_m,pur_thr,lab,pct,ir_best)
			write(purstr,"(f5.1,'%')") pct
			wsum=sum(max(orb_w(:,i_m),0D0))
			if (wsum>1D-8.and.eff_nirrep>1) then
				ir2=maxloc(orb_w(:,i_m),dim=1,mask=(/(ir/=ir_best,ir=1,eff_nirrep)/))
				pct2=100D0*max(orb_w(ir2,i_m),0D0)/wsum
				if (pct<99D0.and.pct2>=0.5D0) then
					write(pct2str,"(f5.1,'%')") pct2
					extrastr="(2nd: "//trim(eff_lab(ir2))//" "//trim(adjustl(pct2str))//")"
				end if
			end if
			if (lab=="?") then
				if (MOtype(i_m)==2) then
					cnt_b(eff_nirrep+1)=cnt_b(eff_nirrep+1)+1
				else
					cnt_a(eff_nirrep+1)=cnt_a(eff_nirrep+1)+1
				end if
			else
				if (MOtype(i_m)==2) then
					cnt_b(ir_best)=cnt_b(ir_best)+1
				else
					cnt_a(ir_best)=cnt_a(ir_best)+1
				end if
			end if
		end if

		ene_ev=MOene(i_m)*au2eV
		if (abs(ene_ev)>=1D100) then
			write(enestr,"(es11.2e3)") ene_ev
		else if (abs(ene_ev)>=999999.5D0) then
			write(enestr,"(es11.3)") ene_ev
		else
			write(enestr,"(f11.3)") ene_ev
		end if
		if (MOocc(i_m)<=-9.999995D0.or.MOocc(i_m)>=99.999995D0) then
			write(occstr,"(es8.1)") MOocc(i_m)
		else
			write(occstr,"(f8.5)") MOocc(i_m)
		end if

		if (MOtype(i_m)==2) then
			write(orbstr,"(i6,'(',i4,')')") i_m,i_m-naorb
		else
			write(orbstr,"(i6,6x)") i_m
		end if
		if (has_beta) then
			write(iunit,"(1x,a12,2x,a11,2x,a8,3x,a3,1x,2x,a4,1x,2x,a6,2x,a)") &
			orbstr,enestr,occstr,orbtypename_short(MOtype(i_m)),lab,purstr,trim(extrastr)
		else
			write(iunit,"(1x,a6,2x,a11,2x,a8,3x,a3,1x,2x,a4,1x,2x,a6,2x,a)") &
			orbstr(1:6),enestr,occstr,orbtypename_short(MOtype(i_m)),lab,purstr,trim(extrastr)
		end if
	end do

	write(iunit,*)
	write(iunit,"(a)") " Irrep orbital count summary:"
	if (from_mem) then
		call print_count_summary(iunit,nsym_mem,symlab_mem(1:nsym_mem),cnt_mem_a(1:nsym_mem),cnt_mem_b(1:nsym_mem),.false.)
	else
		call print_count_summary(iunit,eff_nirrep,eff_lab,cnt_a(1:eff_nirrep),cnt_b(1:eff_nirrep),.true., &
		                         cnt_a(eff_nirrep+1),cnt_b(eff_nirrep+1))
	end if
end subroutine

subroutine accum_mem_count(lab,mtyp,nsym_m,labs_m,ca,cb)
	character(len=4),intent(in) :: lab
	integer,intent(in) :: mtyp
	integer,intent(inout) :: nsym_m,ca(:),cb(:)
	character(len=4),intent(inout) :: labs_m(:)
	integer :: k
	do k=1,nsym_m
		if (labs_m(k)==lab) then
			if (mtyp==2) then; cb(k)=cb(k)+1; else; ca(k)=ca(k)+1; end if
			return
		end if
	end do
	nsym_m=nsym_m+1
	labs_m(nsym_m)=lab
	if (mtyp==2) then; cb(nsym_m)=1; else; ca(nsym_m)=1; end if
end subroutine

subroutine print_count_summary(iunit,nlab,labs,ca,cb,has_unk,unk_a,unk_b)
	integer,intent(in) :: iunit,nlab,ca(nlab),cb(nlab)
	character(len=4),intent(in) :: labs(nlab)
	logical,intent(in) :: has_unk
	integer,intent(in),optional :: unk_a,unk_b
	if (wfntype==1.or.wfntype==4) then
		call write_count_line(iunit,"   Alpha:",nlab,labs,ca,has_unk,unk_a)
		call write_count_line(iunit,"   Beta: ",nlab,labs,cb,has_unk,unk_b)
	else
		call write_count_line(iunit,"  ",nlab,labs,ca,has_unk,unk_a)
	end if
end subroutine

subroutine write_count_line(iunit,prefix,nlab,labs,cnt,has_unk,unk)
	integer,intent(in) :: iunit,nlab,cnt(nlab)
	character(len=*),intent(in) :: prefix
	character(len=4),intent(in) :: labs(nlab)
	logical,intent(in) :: has_unk
	integer,intent(in),optional :: unk
	integer :: k
	write(iunit,"(a)",advance="no") prefix
	do k=1,nlab
		if (cnt(k)>0) write(iunit,"(' ',i0,a)",advance="no") cnt(k),trim(labs(k))
	end do
	if (has_unk.and.present(unk)) then
		if (unk>0) write(iunit,"(' ',i0,'?')",advance="no") unk
	end if
	write(iunit,*)
end subroutine

subroutine prompt_purity_tol(tol_pct,ok)
	real*8,intent(out) :: tol_pct
	integer,intent(out) :: ok
	real*8 :: v
	integer :: ios
	ok=0
	write(*,*)
	write(*,*) "Select orbital irrep purity tolerance (%):"
	write(*,*) "  1: Tight (99%)    2: Normal (90%)    3: Loose (75%)    0: Cancel"
	write(*,*) "  Or input a custom percentage directly (e.g. 85, or 0.85):"
	read(*,*,iostat=ios) v
	if (ios/=0) then
		write(*,*) "Invalid input!"
		return
	end if
	if (abs(v)<1D-12) return
	if (abs(v-1D0)<1D-12) then
		tol_pct=99D0
	else if (abs(v-2D0)<1D-12) then
		tol_pct=90D0
	else if (abs(v-3D0)<1D-12) then
		tol_pct=75D0
	else
		if (v>0D0.and.v<1D0) v=v*100D0
		if (v<=0D0.or.v>100D0) then
			write(*,*) "Error: Purity tolerance must be within (0, 100]!"
			return
		end if
		tol_pct=v
	end if
	ok=1
end subroutine

subroutine store_irrep_range(mask,pur_thr)
	logical,intent(in) :: mask(nmo)
	real*8,intent(in) :: pur_thr
	integer :: i_m,ir_best
	character(len=4) :: lab
	real*8 :: pct
	if (.not.allocated(MOsym)) then
		allocate(MOsym(nmo))
		MOsym="?"
	else if (size(MOsym)/=nmo) then
		deallocate(MOsym)
		allocate(MOsym(nmo))
		MOsym="?"
	end if
	do i_m=1,nmo
		if (.not.mask(i_m)) cycle
		call get_dom_irrep(i_m,pur_thr,lab,pct,ir_best)
		MOsym(i_m)=lab
		saved_pur(i_m)=pct
	end do
end subroutine

subroutine select_orbital_range
	integer :: isel_r,ncore_orb,na_skip,nb_skip,i_m,ios,ninnerele
	write(*,*)
	write(*,*) "Choose orbital range:"
	if (wfntype==0.or.wfntype==1.or.wfntype==2) then
		write(*,*) "1 Valence occupied MOs"
		write(*,*) "2 All occupied MOs"
		write(*,*) "3 All MOs"
		write(*,*) "4 Custom orbital indices"
		read(*,*,iostat=ios) isel_r
		if (ios/=0) return
		if (isel_r==1) then
			call getninnerele(ninnerele,0)
			ncore_orb=ninnerele/2
			selmask=.false.
			if (wfntype==1) then
				na_skip=0;nb_skip=0
				do i_m=1,nmo
					if (MOocc(i_m)<=1D-6) cycle
					if (MOtype(i_m)==1) then
						na_skip=na_skip+1
						if (na_skip>ncore_orb) selmask(i_m)=.true.
					else if (MOtype(i_m)==2) then
						nb_skip=nb_skip+1
						if (nb_skip>ncore_orb) selmask(i_m)=.true.
					end if
				end do
			else
				na_skip=0
				do i_m=1,nmo
					if (MOocc(i_m)<=1D-6) cycle
					na_skip=na_skip+1
					if (na_skip>ncore_orb) selmask(i_m)=.true.
				end do
			end if
			if (count(selmask)==0) then
				write(*,*) "Note: No valence occupied orbitals found; keeping all occupied MOs"
				selmask=(MOocc>1D-6)
				rangestr="All occupied MOs"
			else
				rangestr="Valence occupied MOs"
			end if
		else if (isel_r==2) then
			selmask=(MOocc>1D-6)
			rangestr="All occupied MOs"
		else if (isel_r==3) then
			selmask=.true.
			rangestr="All MOs"
		else if (isel_r==4) then
			call input_custom_orbs
		end if
	else
		write(*,*) "1 Occupied MOs (Occ > 0)"
		write(*,*) "2 All MOs"
		write(*,*) "3 Custom orbital indices"
		read(*,*,iostat=ios) isel_r
		if (ios/=0) return
		if (isel_r==1) then
			selmask=(MOocc>1D-6)
			rangestr="Occupied MOs"
		else if (isel_r==2) then
			selmask=.true.
			rangestr="All MOs"
		else if (isel_r==3) then
			call input_custom_orbs
		end if
	end if
end subroutine

subroutine input_custom_orbs
	integer :: ntmp,i_m
	write(*,"(a,i0)") " Input orbital indices (e.g. 1-10,15,20-25), valid range: 1 to ",nmo
	if (wfntype==1.or.wfntype==4) then
		write(*,"(a,i0,a,i0,a,i0,a)") " (Alpha: 1-",naorb,", Beta: ",naorb+1,"-",nmo,")"
	end if
	read(*,"(a)") c2000tmp
	call str2arr(c2000tmp,ntmp)
	if (ntmp<=0.or.ntmp>nmo) then
		write(*,*) "Error: Invalid orbital index list!"
		return
	end if
	call str2arr(c2000tmp,ntmp,orbarr)
	if (any(orbarr(1:ntmp)<1).or.any(orbarr(1:ntmp)>nmo)) then
		write(*,*) "Error: Orbital index out of range!"
		return
	end if
	selmask=.false.
	do i_m=1,ntmp
		selmask(orbarr(i_m))=.true.
	end do
	rangestr="Custom ("//trim(adjustl(c2000tmp))//")"
end subroutine

subroutine inspect_single_orbital
	integer :: iorb,ios,ir,k,nshow,itmp,ir_best,ichoice
	real*8 :: wsum,pct
	integer,allocatable :: idx_srt(:)
	real*8,allocatable :: wpct(:)
	real*8,parameter :: thr_presets(6)=(/ 99D0,95D0,90D0,80D0,70D0,50D0 /)
	character(len=8),parameter :: tag_pre(6)=(/ "(Tight) ","        ","(Normal)","        ","(Loose) ","        " /)
	character(len=4) :: labs_pre(6),lab_pick
	character(len=12) :: eneaustr,eneevstr
	logical :: mask1(nmo)

	write(*,*)
	if (wfntype==1.or.wfntype==4) then
		write(*,"(a,i0,a,i0,a,i0,a,i0,a)") " Input orbital index (1 to ",nmo,"; Alpha: 1-",naorb,", Beta: ",naorb+1,"-",nmo,"):"
	else
		write(*,"(a,i0,a)") " Input orbital index (1 to ",nmo,"):"
	end if
	read(*,*,iostat=ios) iorb
	if (ios/=0.or.iorb<1.or.iorb>nmo) then
		write(*,*) "Error: Invalid orbital index!"
		return
	end if
	call ensure_engine_ready
	if (.not.ibasis_ok) return
	mask1=.false.
	mask1(iorb)=.true.
	call compute_orbitals_weights(mask1)

	wsum=sum(max(orb_w(:,iorb),0D0))
	if (wsum<=1D-8) then
		write(*,"(/,a,i0,a)") " Orbital ",iorb," has zero norm (e.g. eliminated by linear dependence)"
		return
	end if
	allocate(wpct(eff_nirrep),idx_srt(eff_nirrep))
	wpct=100D0*max(orb_w(:,iorb),0D0)/wsum
	do ir=1,eff_nirrep
		idx_srt(ir)=ir
	end do
	do ir=1,eff_nirrep-1
		do k=ir+1,eff_nirrep
			if (wpct(idx_srt(k))>wpct(idx_srt(ir))) then
				itmp=idx_srt(ir);idx_srt(ir)=idx_srt(k);idx_srt(k)=itmp
			end if
		end do
	end do

	write(*,*)
	if (abs(MOene(iorb))>=9999.5D0) then
		write(eneaustr,"(es12.4)") MOene(iorb)
	else
		write(eneaustr,"(f12.5)") MOene(iorb)
	end if
	if (abs(MOene(iorb)*au2eV)>=999999.5D0) then
		write(eneevstr,"(es12.4)") MOene(iorb)*au2eV
	else
		write(eneevstr,"(f12.3)") MOene(iorb)*au2eV
	end if
	write(*,"(a,i0,'  Ene: ',a,' au (',a,' eV)  Occ:',f8.5,'  Type: ',a)") &
	" Orbital ",iorb,trim(adjustl(eneaustr)),trim(adjustl(eneevstr)),MOocc(iorb),trim(orbtypename(MOtype(iorb)))
	if (allocated(MOsym)) then
		write(*,"(a,a)") " Current irrep in memory: ",trim(MOsym(iorb))
	else
		write(*,"(a)") " Current irrep in memory: (not assigned)"
	end if
	write(*,"(a,a,a)") " Irrep decomposition under ",trim(get_act_pg()),":"
	nshow=0
	do k=1,eff_nirrep
		ir=idx_srt(k)
		if (wpct(ir)>=0.05D0.or.k==1) then
			nshow=nshow+1
			write(*,"(3x,a4,' : ',f7.2,'%')") eff_lab(ir),wpct(ir)
		end if
	end do
	deallocate(wpct,idx_srt)

	write(*,*)
	write(*,*) "Assigned irrep at different purity tolerances:"
	do k=1,6
		call get_dom_irrep(iorb,thr_presets(k),labs_pre(k),pct,ir_best)
		write(*,"(i4,': Purity >=',f5.1,'% ',a8,' -> ',a4,' (',f6.2,'%)')") k,thr_presets(k),tag_pre(k),labs_pre(k),pct
	end do
	write(*,*) "   0: Keep memory unchanged"
	write(*,*) " 1-6: Refresh the corresponding result into memory for this orbital"
	read(*,*,iostat=ios) ichoice
	if (ios/=0.or.ichoice<1.or.ichoice>6) return
	lab_pick=labs_pre(ichoice)
	if (.not.allocated(MOsym)) then
		allocate(MOsym(nmo));MOsym="?"
	else if (size(MOsym)/=nmo) then
		deallocate(MOsym);allocate(MOsym(nmo));MOsym="?"
	end if
	MOsym(iorb)=lab_pick
	saved_pur(iorb)=pct
	write(*,"(a,i0,a,a,a)") " Updated MOsym(",iorb,") = ",trim(lab_pick)," in memory"
end subroutine

subroutine report_state_irrep(iunit,pur_thr)
	integer,intent(in) :: iunit
	real*8,intent(in) :: pur_thr
	logical :: all_occ_sel,all_int_occ,all_double
	integer :: i_m,imult,nocc_a,nocc_b,g,ir,ir_best,k,itmp,idx_s(eff_nirrep)
	real*8,allocatable :: Ca_occ(:,:),Cb_occ(:,:),Wa_occ(:,:),Wb_occ(:,:),Cboth(:,:),UC(:,:),ovlp_a(:,:),ovlp_b(:,:)
	real*8 :: state_w(eff_nirrep),det_a,det_b,chi_st,wsum,spct(eff_nirrep)
	character(len=12) :: mult_str

	if (wfntype==3.or.wfntype==4) then
		write(iunit,"(/,a)") " Note: Electronic state irrep is only computed for single-determinant wavefunctions"
		return
	end if
	all_occ_sel=.true.
	all_int_occ=.true.
	all_double=.true.
	do i_m=1,nmo
		if (MOocc(i_m)>1D-6) then
			if (.not.selmask(i_m)) all_occ_sel=.false.
			if (abs(MOocc(i_m)-dble(nint(MOocc(i_m))))>1D-4) all_int_occ=.false.
			if (abs(MOocc(i_m)-2D0)>1D-4) all_double=.false.
		end if
	end do
	if (.not.all_occ_sel) then
		write(iunit,"(/,a)") " Note: Not all occupied orbitals are included in current range; electronic state irrep skipped"
		return
	end if
	if (.not.all_int_occ) then
		write(iunit,"(/,a)") " Note: Electronic state irrep requires integer orbital occupations"
		return
	end if

	imult=nint(abs(naelec-nbelec))+1
	write(mult_str,"(i0)") imult

	if (wfntype==1) then
		nocc_a=count(MOtype==1.and.nint(MOocc)>=1)
		nocc_b=count(MOtype==2.and.nint(MOocc)>=1)
	else if (wfntype==0.and.all_double) then
		nocc_a=count(nint(MOocc)>=1)
		nocc_b=0
	else
		nocc_a=count(nint(MOocc)>=1)
		nocc_b=count(nint(MOocc)>=2)
	end if

	if (nocc_a>0) then
		allocate(Ca_occ(nbasis,nocc_a),Wa_occ(nbasis,nocc_a),ovlp_a(nocc_a,nocc_a))
		k=0
		do i_m=1,nmo
			if (wfntype==1.and.MOtype(i_m)/=1) cycle
			if (nint(MOocc(i_m))>=1) then
				k=k+1
				Ca_occ(:,k)=CObasa(:,i_m)
			end if
		end do
		call lowdin_orthonormalize(Ca_occ,nocc_a,Wa_occ)
	end if
	if (nocc_b>0) then
		allocate(Cb_occ(nbasis,nocc_b),Wb_occ(nbasis,nocc_b),ovlp_b(nocc_b,nocc_b))
		k=0
		do i_m=1,nmo
			if (wfntype==1) then
				if (MOtype(i_m)==2.and.nint(MOocc(i_m))>=1) then
					k=k+1
					Cb_occ(:,k)=CObasb(:,i_m-naorb)
				end if
			else
				if (nint(MOocc(i_m))>=2) then
					k=k+1
					Cb_occ(:,k)=CObasa(:,i_m)
				end if
			end if
		end do
		call lowdin_orthonormalize(Cb_occ,nocc_b,Wb_occ)
	end if

	if (nocc_a>0.and.nocc_b>0) then
		allocate(Cboth(nbasis,nocc_a+nocc_b),UC(nbasis,nocc_a+nocc_b))
		Cboth(:,1:nocc_a)=Ca_occ
		Cboth(:,nocc_a+1:nocc_a+nocc_b)=Cb_occ
	else if (max(nocc_a,nocc_b)>0) then
		allocate(UC(nbasis,max(nocc_a,nocc_b)))
	end if

	state_w=0D0
	do g=1,eff_nops
		if (nocc_a>0.and.nocc_b>0) then
			call apply_U_mat(g,Cboth,UC,nocc_a+nocc_b)
			ovlp_a=matmul(transpose(Wa_occ),UC(:,1:nocc_a))
			ovlp_b=matmul(transpose(Wb_occ),UC(:,nocc_a+1:nocc_a+nocc_b))
			det_a=signed_det(ovlp_a,nocc_a)
			det_b=signed_det(ovlp_b,nocc_b)
		else if (nocc_a>0) then
			call apply_U_mat(g,Ca_occ,UC,nocc_a)
			ovlp_a=matmul(transpose(Wa_occ),UC)
			det_a=signed_det(ovlp_a,nocc_a)
			if (wfntype==0.and.all_double) then
				det_b=det_a
			else
				det_b=1D0
			end if
		else if (nocc_b>0) then
			call apply_U_mat(g,Cb_occ,UC,nocc_b)
			ovlp_b=matmul(transpose(Wb_occ),UC)
			det_b=signed_det(ovlp_b,nocc_b)
			det_a=1D0
		else
			det_a=1D0
			det_b=1D0
		end if
		chi_st=det_a*det_b
		do ir=1,eff_nirrep
			state_w(ir)=state_w(ir)+eff_proj(ir)*eff_chi(ir,g)*chi_st
		end do
	end do

	if (allocated(Ca_occ)) deallocate(Ca_occ,Wa_occ,ovlp_a)
	if (allocated(Cb_occ)) deallocate(Cb_occ,Wb_occ,ovlp_b)
	if (allocated(Cboth)) deallocate(Cboth)
	if (allocated(UC)) deallocate(UC)

	where (abs(state_w)<1D-10) state_w=0D0
	wsum=sum(max(state_w,0D0))
	if (wsum<=1D-8) then
		write(iunit,"(/,a)") " Electronic state irrep: ? (Unable to determine)"
		return
	end if
	spct=100D0*max(state_w,0D0)/wsum
	ir_best=maxloc(spct,dim=1)
	st_pur=spct(ir_best)
	if (st_pur+1D-6>=pur_thr) then
		st_full_lab=trim(mult_str)//trim(eff_lab(ir_best))
		write(iunit,"(/,a,a,'  (Purity:',f6.2,'%)')") " Electronic state irrep: ",trim(st_full_lab),st_pur
	else
		do ir=1,eff_nirrep
			idx_s(ir)=ir
		end do
		do ir=1,eff_nirrep-1
			do k=ir+1,eff_nirrep
				if (spct(idx_s(k))>spct(idx_s(ir))) then
					itmp=idx_s(ir);idx_s(ir)=idx_s(k);idx_s(k)=itmp
				end if
			end do
		end do
		n_st_top=0
		do k=1,min(3,eff_nirrep)
			if (spct(idx_s(k))>=0.5D0) then
				n_st_top=n_st_top+1
				st_top_lab(n_st_top)=eff_lab(idx_s(k))
				st_top_pct(n_st_top)=spct(idx_s(k))
			end if
		end do
		write(iunit,"(/,a,a,'?  (Below threshold; top: ')",advance="no") " Electronic state irrep: ",trim(mult_str)
		do k=1,n_st_top
			if (k>1) write(iunit,"(', ')",advance="no")
			write(iunit,"(a,1x,f5.1,'%')",advance="no") trim(mult_str)//trim(st_top_lab(k)),st_top_pct(k)
		end do
		write(iunit,"(')')")
	end if
end subroutine

subroutine lowdin_orthonormalize(Cocc,nocc,Wocc)
	integer,intent(in) :: nocc
	real*8,intent(inout) :: Cocc(nbasis,nocc)
	real*8,intent(out) :: Wocc(nbasis,nocc)
	real*8,allocatable :: Smo(:,:),evec(:,:),eval(:),invsq(:,:)
	real*8 :: maxdev
	integer :: i_m,j_m,istat
	if (use_Sbar) then
		Wocc=matmul_blas(Sbar,Cocc,nbasis,nocc,0,0)
	else
		Wocc=matmul_blas(Sbas,Cocc,nbasis,nocc,0,0)
	end if
	allocate(Smo(nocc,nocc))
	Smo=matmul(transpose(Cocc),Wocc)
	maxdev=0D0
	do i_m=1,nocc
		do j_m=1,nocc
			if (i_m==j_m) then
				maxdev=max(maxdev,abs(Smo(i_m,j_m)-1D0))
			else
				maxdev=max(maxdev,abs(Smo(i_m,j_m)))
			end if
		end do
	end do
	if (maxdev>1D-6) then
		allocate(evec(nocc,nocc),eval(nocc),invsq(nocc,nocc))
		call diagsymat(Smo,evec,eval,istat)
		if (istat==0.and.all(eval>1D-12)) then
			invsq=0D0
			do i_m=1,nocc
				do j_m=1,nocc
					invsq(i_m,:)=invsq(i_m,:)+evec(i_m,j_m)*(1D0/sqrt(eval(j_m)))*evec(:,j_m)
				end do
			end do
			Cocc=matmul(Cocc,invsq)
			if (use_Sbar) then
				Wocc=matmul_blas(Sbar,Cocc,nbasis,nocc,0,0)
			else
				Wocc=matmul_blas(Sbas,Cocc,nbasis,nocc,0,0)
			end if
		end if
		deallocate(evec,eval,invsq)
	end if
	deallocate(Smo)
end subroutine

real*8 function signed_det(mat_in,n)
	integer,intent(in) :: n
	real*8,intent(in) :: mat_in(n,n)
	real*8,allocatable :: A_loc(:,:),tmp(:)
	real*8 :: piv,fac,sgn
	integer :: i_m,j_m,k,ipiv
	allocate(A_loc(n,n),tmp(n))
	A_loc=mat_in
	sgn=1D0
	do i_m=1,n-1
		ipiv=i_m
		piv=abs(A_loc(i_m,i_m))
		do k=i_m+1,n
			if (abs(A_loc(k,i_m))>piv) then
				piv=abs(A_loc(k,i_m))
				ipiv=k
			end if
		end do
		if (piv<1D-14) then
			signed_det=0D0
			deallocate(A_loc,tmp)
			return
		end if
		if (ipiv/=i_m) then
			tmp(i_m:n)=A_loc(i_m,i_m:n)
			A_loc(i_m,i_m:n)=A_loc(ipiv,i_m:n)
			A_loc(ipiv,i_m:n)=tmp(i_m:n)
			sgn=-sgn
		end if
		do j_m=i_m+1,n
			fac=A_loc(j_m,i_m)/A_loc(i_m,i_m)
			A_loc(j_m,i_m+1:n)=A_loc(j_m,i_m+1:n)-fac*A_loc(i_m,i_m+1:n)
		end do
	end do
	if (abs(A_loc(n,n))<1D-14) then
		signed_det=0D0
		deallocate(A_loc,tmp)
		return
	end if
	signed_det=sgn
	do i_m=1,n
		signed_det=signed_det*A_loc(i_m,i_m)
	end do
	deallocate(A_loc,tmp)
end function

end subroutine