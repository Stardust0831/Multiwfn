!
! Ref: J. Zhang, J. Chem. Theory Comput. 2018, 14, 2, 572-587
!
module libreta
use ean
use util
implicit none
    type shinfo
        real*8 :: center(3)
        real*8 :: exponent
        integer :: centeridx
        integer :: L
        integer :: indices((MaxL+1)*(MaxL+2)/2) ! For S,P,D,F,G,H
    endtype

    type(shinfo),allocatable :: shell(:)
    integer :: neffprims,neffprimshells,neffprimshellpairs
    real*8,allocatable :: primP(:,:)
    integer,allocatable :: GTFmapping(:) !Sobereva: GTFmapping(i)=j means original GTF i corresponds to effective GTF j

    type(eanargs),allocatable :: ean_args(:) ! It is never deallocated!
    
    integer,parameter :: maxidxL = maxL*(maxL+1)/2+maxL+1
    type(blockargs),allocatable :: block_args(:) ! Grouped by idxLAB = 1..maxidxL
    
contains

    function eleesp2(Cx,Cy,Cz)
    use defvar
    implicit none
        real*8 :: eleesp2,Cx,Cy,Cz
        real*8 :: theta(MaxThetaSize)
        real*8 :: C(3)
        integer :: idxLAB
        ! ================================================
        C(1) = Cx; C(2) = Cy; C(3) = Cz
        eleesp2 = 0D0
        do idxLAB = 1,maxidxL
            if (block_args(idxLAB)%KAB > 0) then
                eleesp2 = eleesp2-eanblock(block_args(idxLAB), C, theta)
            endif
        enddo
    end function
    ! Batched x-line evaluation of electronic ESP at (xarr(1:npts), Cy, Cz).
    subroutine eleesp2_xline(npts, xarr, Cy, Cz, esp_line)
    implicit none
        integer,intent(in) :: npts
        real*8,intent(in) :: xarr(npts), Cy, Cz
        real*8,intent(out) :: esp_line(npts)
        real*8 :: theta(MaxThetaSize)
        integer :: idxLAB
        ! ================================================
        esp_line = 0D0
        do idxLAB = 1,maxidxL
            if (block_args(idxLAB)%KAB > 0) then
                call eanblock_xline(block_args(idxLAB), npts, xarr, Cy, Cz, esp_line, theta)
            endif
        enddo
        esp_line = -esp_line
    end subroutine
    function eleesp2_slow(Cx,Cy,Cz)
    use defvar
    implicit none
        real*8 :: eleesp2_slow,Cx,Cy,Cz
        real*8 :: theta(MaxThetaSize)
        real*8 :: C(3)
        real*8,allocatable :: matV(:,:)
        integer :: i,j
        ! ================================================
        allocate(matV(neffprims, neffprims))
        ! Calculate <kai|1/|r-C||kai>.        
        C(1) = Cx; C(2) = Cy; C(3) = Cz
        !!!!!!!! parallel do schedule(dynamic) private(theta) NUM_THREADS(nthreads)
        do i = 1,neffprimshellpairs
            call calcean(ean_args(i),C,theta)
            do j = 1,ShellPairSize(ean_args(i)%idxLAB)
               matV(ean_args(i)%indices1(j),ean_args(i)%indices2(j)) = theta(TargetStart(ean_args(i)%idxLAB)+j-1)
               matV(ean_args(i)%indices2(j),ean_args(i)%indices1(j)) = theta(TargetStart(ean_args(i)%idxLAB)+j-1)
            enddo    
        enddo
        !!!!!!!! end parallel do
        ! Matrix product.
        eleesp2_slow = 0.
        do i = 1,neffprims
            eleesp2_slow = eleesp2_slow-matV(i,i)*primP(i,i)
        enddo
        do i = 1,neffprims
            do j = 1,i-1
                eleesp2_slow = eleesp2_slow-matV(j,i)*primP(j,i)*2
            enddo
        enddo
        deallocate(matV)
    end function
    
    !!----------- Get Coulomb integral matrix between GTFs. Must invoke initlibreta_slow() before this
    !Cx,Cy,Cz is the reference point. matV has dimension of (nprims,nprims)
    subroutine getVmatprim(Cx,Cy,Cz,matV)
    use defvar
    implicit none
    real*8 Cx,Cy,Cz,theta(MaxThetaSize),C(3)
    real*8 :: matV(nprims,nprims),matVeff(neffprims,neffprims)
    integer :: i,j
    C(1) = Cx; C(2) = Cy; C(3) = Cz
    !!!!!!!! parallel do schedule(dynamic) private(theta) NUM_THREADS(nthreads)
    do i=1,neffprimshellpairs
        call calcean(ean_args(i),C,theta)
        do j=1,ShellPairSize(ean_args(i)%idxLAB)
            matVeff(ean_args(i)%indices1(j),ean_args(i)%indices2(j)) = theta(TargetStart(ean_args(i)%idxLAB)+j-1)
            matVeff(ean_args(i)%indices2(j),ean_args(i)%indices1(j)) = theta(TargetStart(ean_args(i)%idxLAB)+j-1)
        enddo    
    end do
    !do i=1,nprims
    !    write(*,*) i,GTFmapping(i)
    !end do
    !Convert matV in effective GTF to matV in original GTF
    do i=1,nprims
        do j=1,nprims
            matV(i,j)=matVeff(GTFmapping(i),GTFmapping(j))
        end do
    end do
    end subroutine    
    
    ! Must be run once.
    subroutine initlibreta()
    use defvar
    implicit none
        integer :: i,j,k        
        ! ================================================        
        ! Build primivitive shell informaton.
        call formshell()
        ! Build block information.
        !write(*,*) "Doing formblock()"
        call formblock()        
        deallocate(shell)
        deallocate(primP)
        ! Initialize EAB calculations.
        !write(*,*) "Doing initean()"
        call initean()
    end subroutine
    
    subroutine initlibreta_slow()
    use defvar
    implicit none
        integer :: i,j,k
        type(shinfo),allocatable :: shell(:)
        ! ================================================        
        ! Build primivitive shell informaton.
        call formshell_slow(shell)
        
        !write (*,*) nprims, neffprims, neffprimshells
        !do i= 1,nprims
        !    write (*,'(I,I,I,E)') i,b(i)%center, b(i)%type, b(i)%exp
        !enddo
        !do i= 1,neffprimshells
        !    write (*,'(I,I,E\)') i, shell(i)%L,shell(i)%exponent
        !    do j= 1,(shell(i)%L+1)*(shell(i)%L+2)/2
        !        write (*,'(I,\)') shell(i)%indices(j)
        !    enddo
        !    write (*,*) ""
        !enddo

        !Build shell-pair information.
        if (allocated(ean_args)) deallocate(ean_args)
        allocate(ean_args(neffprimshellpairs))
        !$OMP parallel do schedule(dynamic) private(i,j) NUM_THREADS(nthreads)
        do i = 1,neffprimshells
            do j = 1,i
                call calceanargs(shell(i),shell(j),ean_args(i*(i-1)/2+j))
            enddo
        enddo
        !$OMP end parallel do
        deallocate(shell)
        ! Initialize EAB calculations.
        call initean()        
    end subroutine
    
    ! Fast rigorous screening for shell pair (shell1, shell2):
    ! Returns .true. iff the proven supremum bound on |V_ab(C)| over all C in R^3 exceeds PairTol.
    ! Because the bound scales as p^(-(LA+LB+2)/2)*sum|primP|, it cancels the GTF normalization
    ! factors in primP and stays accurate for arbitrarily diffuse functions of any angular momentum.
    logical function shellpair_active(shell1, shell2, PairTol)
        type(shinfo),intent(in) :: shell1, shell2
        real*8,intent(in) :: PairTol
        integer :: LA, LB, n1, n2, i1, i2
        real*8 :: expA, expB, p, mu, AB(3), AB2, muAB2, MAB
        real*8 :: PA_norm, PB_norm, facA, facB, sumD, val, bound
        real*8,parameter :: PI4 = 12.56637061435917295385D0
        ! ================================================
        shellpair_active = .false.
        expA = shell1%exponent
        expB = shell2%exponent
        p = expA + expB
        mu = expA * expB / p
        AB = shell1%center - shell2%center
        AB2 = AB(1)*AB(1) + AB(2)*AB(2) + AB(3)*AB(3)
        muAB2 = mu * AB2
        ! Immediate reject when exp(-mu*AB^2) < 7e-66
        if (muAB2 > 150D0) return

        LA = shell1%L
        LB = shell2%L
        n1 = (LA + 1)*(LA + 2)/2
        n2 = (LB + 1)*(LB + 2)/2
        sumD = 0D0
        do i1 = 1, n1
            do i2 = 1, n2
                sumD = sumD + abs(primP(shell1%indices(i1), shell2%indices(i2)))
            enddo
        enddo
        if (sumD == 0D0) return

        ! Include factor 2 for off-diagonal shell pairs (matching formblock's Dtmp*2)
        if (shell1%indices(1) /= shell2%indices(1)) sumD = sumD * 2D0

        MAB = exp(-muAB2)
        if (LA == 0 .and. LB == 0) then
            ! Exact supremum of |V_ss(C)| over all C in R^3
            bound = (0.5D0 * PI4 / p) * MAB * sumD
        else
            ! Proven supremum bound over all C in R^3:
            ! (4*pi/p)*exp(-mu*AB^2)*(|PA|+sqrt(2*LA/p))^LA*(|PB|+sqrt(2*LB/p))^LB * sum|D|
            val = sqrt(AB2)
            if (LA > 0) then
                PA_norm = (expB / p) * val
                facA = (PA_norm + sqrt(dble(2*LA) / p))**LA
            else
                facA = 1D0
            endif
            if (LB > 0) then
                PB_norm = (expA / p) * val
                facB = (PB_norm + sqrt(dble(2*LB) / p))**LB
            else
                facB = 1D0
            endif
            bound = (PI4 / p) * MAB * facA * facB * sumD
        endif
        if (bound > PairTol) shellpair_active = .true.
    end function

    ! Form block information (grouped solely by angular-momentum class idxLAB = 1..maxidxL).
    subroutine formblock()
    use defvar
        real*8,parameter :: PairTol = 1D-12
        integer,allocatable :: row_off(:,:)
        integer :: lcnt(maxidxL), pos(maxidxL)
        type(eanargs) :: ean_args0
        real*8 :: Dtmp(((MaxL+1)*(MaxL+2)/2)**2)
        integer :: i,j,k,KAB,idxLAB,spsz,LA,LB,cnt
        ! ================================================
        ! Preparation.
        if (allocated(block_args)) deallocate(block_args)
        allocate(block_args(maxidxL))
        do idxLAB = 1,maxidxL
            block_args(idxLAB)%KAB = 0
            block_args(idxLAB)%idxLAB = idxLAB
        enddo
        allocate(row_off(maxidxL, neffprimshells))
        ! Pass 1: count screened-in primitive shell pairs per (idxLAB, row i) in parallel.
        !$OMP parallel do schedule(dynamic) private(i,j,LA,LB,idxLAB,lcnt) NUM_THREADS(nthreads)
        do i = 1,neffprimshells
            lcnt = 0
            do j = 1,i
                if (shellpair_active(shell(i), shell(j), PairTol)) then
                    LA = max(shell(i)%L, shell(j)%L)
                    LB = min(shell(i)%L, shell(j)%L)
                    idxLAB = LA*(LA+1)/2 + LB + 1
                    lcnt(idxLAB) = lcnt(idxLAB) + 1
                endif
            enddo
            row_off(:, i) = lcnt(:)
        enddo
        !$OMP end parallel do
        ! Prefix sum to obtain deterministic lock-free write offsets per row.
        do idxLAB = 1,maxidxL
            KAB = 0
            do i = 1,neffprimshells
                cnt = row_off(idxLAB, i)
                row_off(idxLAB, i) = KAB
                KAB = KAB + cnt
            enddo
            block_args(idxLAB)%KAB = KAB
            if (KAB > 0) then
                allocate(block_args(idxLAB)%p(KAB))
                allocate(block_args(idxLAB)%rec_p2(KAB))
                allocate(block_args(idxLAB)%MABdps(KAB))
                allocate(block_args(idxLAB)%centerP(3,KAB))
                allocate(block_args(idxLAB)%PA(3,KAB))
                allocate(block_args(idxLAB)%Dtilde(CTRSize(idxLAB),KAB))
                if (MPSize(idxLAB) > 0) then
                    allocate(block_args(idxLAB)%mp(MPSize(idxLAB),KAB))
                endif
            endif
        enddo
        ! Pass 2: store screened-in pairs and pre-transform density via adjoint HRR in parallel.
        !$OMP parallel do schedule(dynamic) private(i,j,k,KAB,idxLAB,spsz,pos,ean_args0,Dtmp) NUM_THREADS(nthreads)
        do i = 1,neffprimshells
            pos(:) = row_off(:, i)
            do j = 1,i
                if (.not. shellpair_active(shell(i), shell(j), PairTol)) cycle
                call calceanargs(shell(i),shell(j),ean_args0)
                idxLAB = ean_args0%idxLAB
                pos(idxLAB) = pos(idxLAB) + 1
                KAB = pos(idxLAB)
                block_args(idxLAB)%p(KAB) = ean_args0%p
                block_args(idxLAB)%rec_p2(KAB) = ean_args0%rec_p2
                block_args(idxLAB)%MABdps(KAB) = ean_args0%MABdps
                block_args(idxLAB)%centerP(:,KAB) = ean_args0%centerP
                block_args(idxLAB)%PA(:,KAB) = ean_args0%PA
                spsz = ShellPairSize(idxLAB)
                do k = 1,spsz
                    Dtmp(k) = primP(ean_args0%indices1(k),ean_args0%indices2(k))
                enddo
                if (ean_args0%indices1(1) /= ean_args0%indices2(1)) then
                    Dtmp(1:spsz) = Dtmp(1:spsz)*2D0
                endif
                call adjoint_hrr(LAofIdx(idxLAB), LBofIdx(idxLAB), ean_args0%AB, Dtmp(1:spsz), &
                    block_args(idxLAB)%Dtilde(:,KAB))
                if (MPSize(idxLAB) > 0) then
                    call build_multipole(LAofIdx(idxLAB), LBofIdx(idxLAB), ean_args0%p, ean_args0%MABdps, &
                        ean_args0%PA, block_args(idxLAB)%Dtilde(:,KAB), block_args(idxLAB)%mp(:,KAB))
                endif
            enddo
        enddo
        !$OMP end parallel do
        deallocate(row_off)
    end subroutine
    
    ! Calculate arguments for ean calculation.
    subroutine calceanargs(shell1, shell2, args)
        type(shinfo),intent(in) :: shell1,shell2
        type(eanargs),intent(out) :: args    
        ! ================================================
        if (shell1%L > shell2%L) then
            call calceanargs_core(shell1, shell2, args)
        else
            if (shell1%L < shell2%L) then
                call calceanargs_core(shell2, shell1, args)
            else
                if (shell1%centeridx >= shell2%centeridx) then
                    call calceanargs_core(shell1, shell2, args)
                else
                    call calceanargs_core(shell2, shell1, args)
                endif
            endif
        endif
    end subroutine 
    
    ! Do not call this directly. Use caleanargs.    
    subroutine calceanargs_core(shellA, shellB, args)
    use defvar
        type(shinfo),intent(in) :: shellA,shellB
        type(eanargs),intent(out) :: args    
        real*8 :: LA,expA,centerA(3),LB,expB,centerB(3)
        real*8 :: mu,AB2,MAB
        integer :: iA,iB,iAB
        ! ================================================
        LA = shellA%L; expA = shellA%exponent; centerA = shellA%center
        LB = shellB%L; expB = shellB%exponent; centerB = shellB%center
        args%p = expA+expB
        mu = expA*expB/args%p
        args%rec_p2 = 0.5/args%p
        args%AB = centerA-centerB
        AB2 = dot_product(args%AB, args%AB)
        MAB = exp(-mu*AB2)
        args%MABdps = MAB/args%p
        args%centerP = (centerA*expA+centerB*expB)/args%p
        args%PA = args%centerP-centerA
        args%idxLAB = LA*(LA+1)/2+LB+1
        ! Indices.
        args%maxD = -1
        iAB = 1
        do iA = 1,(LA+1)*(LA+2)/2
            do iB = 1,(LB+1)*(LB+2)/2
                args%indices1(iAB) = shellA%indices(iA)
                args%indices2(iAB) = shellB%indices(iB)
                iAB = iAB+1
                args%maxD = max(args%maxD, abs(primP(shellA%indices(iA),shellB%indices(iB))))
            enddo
        enddo
        ! idxRAB
        iA = shellA%centeridx; iB = shellB%centeridx
        if (iA == iB) then
            iA = 1; iB = 1
        endif
        args%idxRAB = (iA-1)*ncenter+iB
    end subroutine
    
    subroutine formshell()
    use defvar
    implicit none
        integer :: i,iprim,ishell,j
        type(primtype),allocatable :: effb(:)
        logical,allocatable :: bflag(:)
        real*8,allocatable :: effCO(:,:)
        ! ================================================
        !Generate effb.
        allocate(effb(nprims));
        allocate(bflag(nprims)); bflag = .false.     
        allocate(effCO(nmo,nprims)); effCO = 0.
        neffprims = 1
        do i = 1,nprims
            if (.not. bflag(i)) then
                effb(neffprims) = b(i)                
                do j = i,nprims
                    if(b(j)%center == b(i)%center .and. b(j)%type == b(i)%type .and. b(j)%exp == b(i)%exp) then
                        bflag(j) = .true.
                        effCO(:,neffprims) = effCO(:,neffprims)+CO(:,j)
                    endif
                enddo
                neffprims = neffprims+1
            endif
        enddo
        neffprims = neffprims-1
        deallocate(bflag)
        ! Build shell.
        neffprimshells = nprims ! An initial guess.
        if (allocated(shell)) deallocate(shell)
        allocate(shell(neffprimshells))        
        ishell = 1
        iprim = 1
        do while(iprim <= neffprims) 
            ! S 
            if (effb(iprim)%type == 1) then
                shell(ishell)%center = (/a(effb(iprim)%center)%x,a(effb(iprim)%center)%y,a(effb(iprim)%center)%z/)
                shell(ishell)%exponent = effb(iprim)%exp
                shell(ishell)%centeridx = effb(iprim)%center
                shell(ishell)%L = 0
                shell(ishell)%indices(1) = iprim
                ishell = ishell+1
            endif
            ! P
            if (effb(iprim)%type == 2) then
                shell(ishell)%center = (/a(effb(iprim)%center)%x,a(effb(iprim)%center)%y,a(effb(iprim)%center)%z/)
                shell(ishell)%exponent = effb(iprim)%exp
                shell(ishell)%centeridx = effb(iprim)%center
                shell(ishell)%L = 1
                do i= 1,neffprims
                    if (effb(i)%center == effb(iprim)%center .and. effb(i)%exp == effb(iprim)%exp .and. &
                        effb(i)%type >= 2 .and. effb(i)%type <= 4) then
                        if (effb(i)%type == 2) shell(ishell)%indices(1) = i
                        if (effb(i)%type == 3) shell(ishell)%indices(2) = i
                        if (effb(i)%type == 4) shell(ishell)%indices(3) = i
                    endif
                enddo
                ishell = ishell+1
            endif
            ! D
            if (effb(iprim)%type == 5) then
                shell(ishell)%center = (/a(effb(iprim)%center)%x,a(effb(iprim)%center)%y,a(effb(iprim)%center)%z/)
                shell(ishell)%exponent = effb(iprim)%exp
                shell(ishell)%centeridx = effb(iprim)%center
                shell(ishell)%L = 2
                do i=1,neffprims
                    if (effb(i)%center == effb(iprim)%center .and. effb(i)%exp == effb(iprim)%exp .and. &
                        effb(i)%type >= 5 .and. effb(i)%type <= 10) then
                        if (effb(i)%type == 5) shell(ishell)%indices(1) = i
                        if (effb(i)%type == 6) shell(ishell)%indices(4) = i
                        if (effb(i)%type == 7) shell(ishell)%indices(6) = i
                        if (effb(i)%type == 8) shell(ishell)%indices(2) = i
                        if (effb(i)%type == 9) shell(ishell)%indices(3) = i
                        if (effb(i)%type == 10) shell(ishell)%indices(5) = i
                    endif
                enddo
                ishell = ishell+1
            endif
            ! F
            if (effb(iprim)%type == 11) then
                shell(ishell)%center = (/a(effb(iprim)%center)%x,a(effb(iprim)%center)%y,a(effb(iprim)%center)%z/)
                shell(ishell)%exponent = effb(iprim)%exp
                shell(ishell)%centeridx = effb(iprim)%center
                shell(ishell)%L = 3
                do i=1,neffprims
                    if (effb(i)%center == effb(iprim)%center .and. effb(i)%exp == effb(iprim)%exp .and. &
                        effb(i)%type >= 11 .and. effb(i)%type <= 20) then
                        if (effb(i)%type == 11) shell(ishell)%indices(1) = i
                        if (effb(i)%type == 12) shell(ishell)%indices(7) = i
                        if (effb(i)%type == 13) shell(ishell)%indices(10) = i
                        if (effb(i)%type == 14) shell(ishell)%indices(2) = i
                        if (effb(i)%type == 15) shell(ishell)%indices(3) = i
                        if (effb(i)%type == 16) shell(ishell)%indices(8) = i
                        if (effb(i)%type == 17) shell(ishell)%indices(4) = i
                        if (effb(i)%type == 18) shell(ishell)%indices(6) = i
                        if (effb(i)%type == 19) shell(ishell)%indices(9) = i
                        if (effb(i)%type == 20) shell(ishell)%indices(5) = i
                    endif
                enddo
                ishell = ishell+1
            endif
            ! G
            if (effb(iprim)%type == 21) then
                shell(ishell)%center = (/a(effb(iprim)%center)%x,a(effb(iprim)%center)%y,a(effb(iprim)%center)%z/)
                shell(ishell)%exponent = effb(iprim)%exp
                shell(ishell)%centeridx = effb(iprim)%center
                shell(ishell)%L = 4
                do i=1,neffprims
                    if (effb(i)%center == effb(iprim)%center .and. effb(i)%exp == effb(iprim)%exp .and. &
                        effb(i)%type >= 21 .and. effb(i)%type <= 35) then
                        if (effb(i)%type == 21) shell(ishell)%indices(15) = i
                        if (effb(i)%type == 22) shell(ishell)%indices(14) = i
                        if (effb(i)%type == 23) shell(ishell)%indices(13) = i
                        if (effb(i)%type == 24) shell(ishell)%indices(12) = i
                        if (effb(i)%type == 25) shell(ishell)%indices(11) = i
                        if (effb(i)%type == 26) shell(ishell)%indices(10) = i
                        if (effb(i)%type == 27) shell(ishell)%indices(9) = i
                        if (effb(i)%type == 28) shell(ishell)%indices(8) = i
                        if (effb(i)%type == 29) shell(ishell)%indices(7) = i
                        if (effb(i)%type == 30) shell(ishell)%indices(6) = i
                        if (effb(i)%type == 31) shell(ishell)%indices(5) = i
                        if (effb(i)%type == 32) shell(ishell)%indices(4) = i
                        if (effb(i)%type == 33) shell(ishell)%indices(3) = i
                        if (effb(i)%type == 34) shell(ishell)%indices(2) = i
                        if (effb(i)%type == 35) shell(ishell)%indices(1) = i
                    endif
                enddo
                ishell = ishell+1
            endif
            ! H
            if (effb(iprim)%type == 36) then
                shell(ishell)%center = (/a(effb(iprim)%center)%x,a(effb(iprim)%center)%y,a(effb(iprim)%center)%z/)
                shell(ishell)%exponent = effb(iprim)%exp
                shell(ishell)%centeridx = effb(iprim)%center
                shell(ishell)%L = 5
                do i=1,neffprims
                    if (effb(i)%center == effb(iprim)%center .and. effb(i)%exp == effb(iprim)%exp .and. &
                        effb(i)%type >= 36 .and. effb(i)%type <= 56) then
                        if (effb(i)%type == 36) shell(ishell)%indices(21) = i
                        if (effb(i)%type == 37) shell(ishell)%indices(20) = i
                        if (effb(i)%type == 38) shell(ishell)%indices(19) = i
                        if (effb(i)%type == 39) shell(ishell)%indices(18) = i
                        if (effb(i)%type == 40) shell(ishell)%indices(17) = i
                        if (effb(i)%type == 41) shell(ishell)%indices(16) = i
                        if (effb(i)%type == 42) shell(ishell)%indices(15) = i
                        if (effb(i)%type == 43) shell(ishell)%indices(14) = i
                        if (effb(i)%type == 44) shell(ishell)%indices(13) = i
                        if (effb(i)%type == 45) shell(ishell)%indices(12) = i
                        if (effb(i)%type == 46) shell(ishell)%indices(11) = i
                        if (effb(i)%type == 47) shell(ishell)%indices(10) = i
                        if (effb(i)%type == 48) shell(ishell)%indices(9) = i
                        if (effb(i)%type == 49) shell(ishell)%indices(8) = i
                        if (effb(i)%type == 50) shell(ishell)%indices(7) = i
                        if (effb(i)%type == 51) shell(ishell)%indices(6) = i
                        if (effb(i)%type == 52) shell(ishell)%indices(5) = i
                        if (effb(i)%type == 53) shell(ishell)%indices(4) = i
                        if (effb(i)%type == 54) shell(ishell)%indices(3) = i
                        if (effb(i)%type == 55) shell(ishell)%indices(2) = i
                        if (effb(i)%type == 56) shell(ishell)%indices(1) = i
                    endif
                enddo
                ishell = ishell+1
            endif
            iprim = iprim+1
        enddo
        deallocate(effb)   
        neffprimshells = ishell-1
        neffprimshellpairs = neffprimshells*(neffprimshells+1)/2
        ! Build primitive density matrix primP(neffprims, neffprims) via BLAS.
        call build_primP(effCO)
        deallocate(effCO)
        !call walltime(iwalltime2)
        !write(*,"(' Calculation took up wall clock time',i10,' s')") iwalltime2-iwalltime1
    end subroutine

    ! Construct primitive-GTF density matrix primP(1:neffprims, 1:neffprims) using BLAS.
    ! Respects imodwfn==1 (modified integer occupations) and uses DGEMM for all wavefunction types.
    subroutine build_primP(effCO)
    use defvar
    implicit none
        real*8,intent(in) :: effCO(:,:)
        real*8,allocatable :: tmpA(:,:), tmpB(:,:)
        integer :: i, k, naint, nbint, ibbeg, ibend, nocc, iocc
        ! ================================================
        if (allocated(primP)) deallocate(primP)
        allocate(primP(neffprims, neffprims))
        primP = 0D0
        naint = nint(naelec)
        nbint = nint(nbelec)
        if (wfntype == 0 .and. imodwfn == 0) then ! Unmodified R wavefunction
            if (naint > 0) then
                allocate(tmpA(neffprims, naint))
                do k = 1, naint
                    tmpA(:, k) = effCO(k, 1:neffprims)
                enddo
                primP = matmul_blas(tmpA, tmpA, neffprims, neffprims, 0, 1)
                primP = primP * 2D0
                deallocate(tmpA)
            endif
        else if (wfntype == 1 .and. imodwfn == 0) then ! Unmodified U wavefunction
            if (naint > 0) then
                allocate(tmpA(neffprims, naint))
                do k = 1, naint
                    tmpA(:, k) = effCO(k, 1:neffprims)
                enddo
                primP = matmul_blas(tmpA, tmpA, neffprims, neffprims, 0, 1)
                deallocate(tmpA)
            endif
            if (nbint > 0) then
                ibbeg = nmo + 1
                do k = 1, nmo
                    if (MOtype(k) == 2) then
                        ibbeg = k
                        exit
                    endif
                enddo
                ibend = ibbeg - 1 + nbint
                if (ibend <= nmo) then
                    allocate(tmpA(neffprims, nbint))
                    do k = 1, nbint
                        tmpA(:, k) = effCO(ibbeg + k - 1, 1:neffprims)
                    enddo
                    primP = primP + matmul_blas(tmpA, tmpA, neffprims, neffprims, 0, 1)
                    deallocate(tmpA)
                endif
            endif
        else ! RO wavefunction, post-HF / natural orbitals, or modified occupations (imodwfn==1)
            nocc = 0
            do k = 1, nmo
                if (MOocc(k) /= 0D0) nocc = nocc + 1
            enddo
            if (nocc > 0) then
                allocate(tmpA(neffprims, nocc), tmpB(neffprims, nocc))
                iocc = 0
                do k = 1, nmo
                    if (MOocc(k) == 0D0) cycle
                    iocc = iocc + 1
                    do i = 1, neffprims
                        tmpA(i, iocc) = effCO(k, i)
                        tmpB(i, iocc) = MOocc(k) * effCO(k, i)
                    enddo
                enddo
                primP = matmul_blas(tmpA, tmpB, neffprims, neffprims, 0, 1)
                deallocate(tmpA, tmpB)
            endif
        endif
    end subroutine
    
    subroutine formshell_slow(shell)
    use defvar
    implicit none
        type(shinfo),allocatable,intent(out) :: shell(:)
        integer :: i,iprim,ishell,j
        type(primtype),allocatable :: effb(:)
        logical,allocatable :: bflag(:)
        real*8,allocatable :: effCO(:,:)
        ! ================================================
        !Generate effb.
        !Sobereva: Also constructing GTFmapping
        allocate(effb(nprims));
        allocate(bflag(nprims)); bflag = .false.     
        allocate(effCO(nmo,nprims)); effCO = 0.
        if (allocated(GTFmapping)) deallocate(GTFmapping)
        allocate(GTFmapping(nprims)) !Sobereva
        neffprims = 1
        do i = 1,nprims
            if (.not. bflag(i)) then
                effb(neffprims) = b(i)
                GTFmapping(i)=neffprims !Sobereva
                do j = i,nprims
                    if(b(j)%center == b(i)%center .and. b(j)%type == b(i)%type .and. b(j)%exp == b(i)%exp) then
                        bflag(j) = .true.
                        effCO(:,neffprims) = effCO(:,neffprims)+CO(:,j)
                        GTFmapping(j)=neffprims !Sobereva
                    endif
                enddo
                neffprims = neffprims+1
            endif
        enddo
        neffprims = neffprims-1
        deallocate(bflag)
        ! Build shell.
        neffprimshells = nprims ! An initial guess.
        if (allocated(shell)) deallocate(shell)
        allocate(shell(neffprimshells))        
        ishell = 1
        iprim = 1
        do while(iprim <= neffprims) 
            ! S 
            if (effb(iprim)%type == 1) then
                shell(ishell)%center = (/a(effb(iprim)%center)%x,a(effb(iprim)%center)%y,a(effb(iprim)%center)%z/)
                shell(ishell)%exponent = effb(iprim)%exp
                shell(ishell)%centeridx = effb(iprim)%center
                shell(ishell)%L = 0
                shell(ishell)%indices(1) = iprim
                ishell = ishell+1
            endif
            ! P
            if (effb(iprim)%type == 2) then
                shell(ishell)%center = (/a(effb(iprim)%center)%x,a(effb(iprim)%center)%y,a(effb(iprim)%center)%z/)
                shell(ishell)%exponent = effb(iprim)%exp
                shell(ishell)%centeridx = effb(iprim)%center
                shell(ishell)%L = 1
                do i= 1,neffprims
                    if (effb(i)%center == effb(iprim)%center .and. effb(i)%exp == effb(iprim)%exp .and. &
                        effb(i)%type >= 2 .and. effb(i)%type <= 4) then
                        if (effb(i)%type == 2) shell(ishell)%indices(1) = i
                        if (effb(i)%type == 3) shell(ishell)%indices(2) = i
                        if (effb(i)%type == 4) shell(ishell)%indices(3) = i
                    endif
                enddo
                ishell = ishell+1
            endif
            ! D
            if (effb(iprim)%type == 5) then
                shell(ishell)%center = (/a(effb(iprim)%center)%x,a(effb(iprim)%center)%y,a(effb(iprim)%center)%z/)
                shell(ishell)%exponent = effb(iprim)%exp
                shell(ishell)%centeridx = effb(iprim)%center
                shell(ishell)%L = 2
                do i=1,neffprims
                    if (effb(i)%center == effb(iprim)%center .and. effb(i)%exp == effb(iprim)%exp .and. &
                        effb(i)%type >= 5 .and. effb(i)%type <= 10) then
                        if (effb(i)%type == 5) shell(ishell)%indices(1) = i
                        if (effb(i)%type == 6) shell(ishell)%indices(4) = i
                        if (effb(i)%type == 7) shell(ishell)%indices(6) = i
                        if (effb(i)%type == 8) shell(ishell)%indices(2) = i
                        if (effb(i)%type == 9) shell(ishell)%indices(3) = i
                        if (effb(i)%type == 10) shell(ishell)%indices(5) = i
                    endif
                enddo
                ishell = ishell+1
            endif
            ! F
            if (effb(iprim)%type == 11) then
                shell(ishell)%center = (/a(effb(iprim)%center)%x,a(effb(iprim)%center)%y,a(effb(iprim)%center)%z/)
                shell(ishell)%exponent = effb(iprim)%exp
                shell(ishell)%centeridx = effb(iprim)%center
                shell(ishell)%L = 3
                do i=1,neffprims
                    if (effb(i)%center == effb(iprim)%center .and. effb(i)%exp == effb(iprim)%exp .and. &
                        effb(i)%type >= 11 .and. effb(i)%type <= 20) then
                        if (effb(i)%type == 11) shell(ishell)%indices(1) = i
                        if (effb(i)%type == 12) shell(ishell)%indices(7) = i
                        if (effb(i)%type == 13) shell(ishell)%indices(10) = i
                        if (effb(i)%type == 14) shell(ishell)%indices(2) = i
                        if (effb(i)%type == 15) shell(ishell)%indices(3) = i
                        if (effb(i)%type == 16) shell(ishell)%indices(8) = i
                        if (effb(i)%type == 17) shell(ishell)%indices(4) = i
                        if (effb(i)%type == 18) shell(ishell)%indices(6) = i
                        if (effb(i)%type == 19) shell(ishell)%indices(9) = i
                        if (effb(i)%type == 20) shell(ishell)%indices(5) = i
                    endif
                enddo
                ishell = ishell+1
            endif
            ! G
            if (effb(iprim)%type == 21) then
                shell(ishell)%center = (/a(effb(iprim)%center)%x,a(effb(iprim)%center)%y,a(effb(iprim)%center)%z/)
                shell(ishell)%exponent = effb(iprim)%exp
                shell(ishell)%centeridx = effb(iprim)%center
                shell(ishell)%L = 4
                do i=1,neffprims
                    if (effb(i)%center == effb(iprim)%center .and. effb(i)%exp == effb(iprim)%exp .and. &
                        effb(i)%type >= 21 .and. effb(i)%type <= 35) then
                        if (effb(i)%type == 21) shell(ishell)%indices(15) = i
                        if (effb(i)%type == 22) shell(ishell)%indices(14) = i
                        if (effb(i)%type == 23) shell(ishell)%indices(13) = i
                        if (effb(i)%type == 24) shell(ishell)%indices(12) = i
                        if (effb(i)%type == 25) shell(ishell)%indices(11) = i
                        if (effb(i)%type == 26) shell(ishell)%indices(10) = i
                        if (effb(i)%type == 27) shell(ishell)%indices(9) = i
                        if (effb(i)%type == 28) shell(ishell)%indices(8) = i
                        if (effb(i)%type == 29) shell(ishell)%indices(7) = i
                        if (effb(i)%type == 30) shell(ishell)%indices(6) = i
                        if (effb(i)%type == 31) shell(ishell)%indices(5) = i
                        if (effb(i)%type == 32) shell(ishell)%indices(4) = i
                        if (effb(i)%type == 33) shell(ishell)%indices(3) = i
                        if (effb(i)%type == 34) shell(ishell)%indices(2) = i
                        if (effb(i)%type == 35) shell(ishell)%indices(1) = i
                    endif
                enddo
                ishell = ishell+1
            endif
            ! H
            if (effb(iprim)%type == 36) then
                shell(ishell)%center = (/a(effb(iprim)%center)%x,a(effb(iprim)%center)%y,a(effb(iprim)%center)%z/)
                shell(ishell)%exponent = effb(iprim)%exp
                shell(ishell)%centeridx = effb(iprim)%center
                shell(ishell)%L = 5
                do i=1,neffprims
                    if (effb(i)%center == effb(iprim)%center .and. effb(i)%exp == effb(iprim)%exp .and. &
                        effb(i)%type >= 36 .and. effb(i)%type <= 56) then
                        if (effb(i)%type == 36) shell(ishell)%indices(21) = i
                        if (effb(i)%type == 37) shell(ishell)%indices(20) = i
                        if (effb(i)%type == 38) shell(ishell)%indices(19) = i
                        if (effb(i)%type == 39) shell(ishell)%indices(18) = i
                        if (effb(i)%type == 40) shell(ishell)%indices(17) = i
                        if (effb(i)%type == 41) shell(ishell)%indices(16) = i
                        if (effb(i)%type == 42) shell(ishell)%indices(15) = i
                        if (effb(i)%type == 43) shell(ishell)%indices(14) = i
                        if (effb(i)%type == 44) shell(ishell)%indices(13) = i
                        if (effb(i)%type == 45) shell(ishell)%indices(12) = i
                        if (effb(i)%type == 46) shell(ishell)%indices(11) = i
                        if (effb(i)%type == 47) shell(ishell)%indices(10) = i
                        if (effb(i)%type == 48) shell(ishell)%indices(9) = i
                        if (effb(i)%type == 49) shell(ishell)%indices(8) = i
                        if (effb(i)%type == 50) shell(ishell)%indices(7) = i
                        if (effb(i)%type == 51) shell(ishell)%indices(6) = i
                        if (effb(i)%type == 52) shell(ishell)%indices(5) = i
                        if (effb(i)%type == 53) shell(ishell)%indices(4) = i
                        if (effb(i)%type == 54) shell(ishell)%indices(3) = i
                        if (effb(i)%type == 55) shell(ishell)%indices(2) = i
                        if (effb(i)%type == 56) shell(ishell)%indices(1) = i
                    endif
                enddo
                ishell = ishell+1
            endif
            iprim = iprim+1
        enddo
        deallocate(effb)   
        neffprimshells = ishell-1
        neffprimshellpairs = neffprimshells*(neffprimshells+1)/2
        ! Build primitive density matrix primP(neffprims, neffprims) via BLAS.
        call build_primP(effCO)
        deallocate(effCO)
        !call walltime(iwalltime2)
        !write(*,"(' Calculation took up wall clock time',i10,' s')") iwalltime2-iwalltime1
    end subroutine
end module
