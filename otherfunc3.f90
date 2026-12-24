!-------- Main interface of various other functions part 2
subroutine otherfunc3_main
implicit real*8 (a-h,o-z)

do while(.true.)
	write(*,*)
    call menutitle("Other functions (Part 3)",10,2)
	write(*,*) "0 Return"
	write(*,*) "1 Viewing free regions and calculating free volume in a cell"
	write(*,*) "2 Fitting atomic radial density as linear combination of multiple STOs or GTFs"
    write(*,*) "4 Simulating scanning tunneling microscope (STM) image"
    write(*,*) "5 Calculate electric dipole/multipole moments and electronic spatial extent"
    write(*,*) "6 Calculate energies of present orbitals by inputting Fock matrix"
    write(*,*) "7 Geometry operation on the present system"
    write(*,*) "8 Plot surface distance projection map"
    write(*,*) "9 Determine Fermi level"
    write(*,*) "10 Geometry optimization and vibrational analysis by UFF/MMFF94/GAFF2"
    write(*,*) "11 Evaluate Dyson orbital between two single-determinant wavefunctions"
    write(*,*) "12 Calculate charge transfer integral (electronic coupling)"
    write(*,*) "13 Generate microsolvation clusters by molecular dynamics"
	read(*,*) isel
	if (isel==0) then
		return
	else if (isel==1) then
        call freeregion
	else if (isel==2) then
        call fitatmdens
	else if (isel==4) then
        call STM
    else if (isel==5) then
        call calc_multipole
    else if (isel==6) then
        call calc_orb_energy
    else if (isel==7) then
        call geom_operation
    else if (isel==8) then
        call molsurf_distmap
    else if (isel==9) then
        call calc_Fermi_level
    else if (isel==10) then
        call geomopt_main
    else if (isel==11) then
        call calc_Dyson
    else if (isel==12) then
        call calc_transfer_integral
    else if (isel==13) then
        call solvater_main
	end if
end do
end subroutine



!!--------- Viewing free regions and calculating free volume in a box
!  Error function with scale factor of 1.0 is used. Because Becke function even with n_iter=1 is to sharp, isosurface will even occur &
!in the center region between two stacking aromatic rings. While Gaussian function decays to slow to be employed as a general choice, &
!it is quite artificial when lots of atoms are crowded in small area, because their effect are accumulated too much in the region far away from nuclei
subroutine freeregion
use defvar
use GUI
use util
implicit real*8 (a-h,o-z)
character c80tmp*80
integer :: ismooth=1,iclosebound=1,ismoothmethod=3,nBeckeiter=1
real*8 :: sclrad=1,xyzA(3),xyzB(3),Gauss_radmulti=2D0,erfscl=1D0
real*8,allocatable :: cubmat_smooth(:,:,:)

if (ifPBC>0) then
    iPBC=1
else
    iPBC=0
end if

do while(.true.)
    do while(.true.)
        write(*,*)
        write(*,*) " -------- Viewing free regions and calculating free volume in a cell --------"
        write(*,*) "0 Return"
        write(*,*) "1 Set grid and start calculation"
        if (iPBC==1) write(*,*) "2 Toggle considering periodic boundary condition, current: Yes"
        if (iPBC==0) write(*,*) "2 Toggle considering periodic boundary condition, current: No"
        if (ismooth==1) then
            write(*,*) "3 Toggle calculating smoothed grid data of free regions, current: Yes"
            if (ismoothmethod==1) write(*,"(a,f4.1)") " 4 Set method of smoothing, current: Gaussian function, FWHM is vdW radius multiplied by",Gauss_radmulti
            if (ismoothmethod==2) write(*,"(a,i2)") " 4 Set method of smoothing, current: Becke function, number of iterations is",nBeckeiter
            if (ismoothmethod==3) write(*,"(a,f5.2)") " 4 Set method of smoothing, current: Error function, scale factor:",erfscl
        else
            write(*,*) "3 Toggle calculating smoothed grid data of free regions, current: No"
        end if
        if (iclosebound==0) write(*,"(' 5 Toggle making isosurface closed at boundary, current: No')")
        if (iclosebound==1) write(*,"(' 5 Toggle making isosurface closed at boundary, current: Yes')")
        write(*,"(' 6 Set scale factor of vdW radii for calculating free volume and raw free region, current:',f6.3)") sclrad
    
        read(*,*) isel
        if (isel==0) then
            return
        else if (isel==1) then
            exit
        else if (isel==2) then
            if (iPBC==1) then
                iPBC=0
            else
                iPBC=1
            end if
        else if (isel==3) then
            if (ismooth==1) then
                ismooth=0
            else
                ismooth=1
            end if
        else if (isel==4) then
            write(*,*) "Choose the switching function used to calculate smoothed grid data"
            write(*,*) "1 Gaussian function"
            write(*,*) "2 Becke function (transformed)"
            write(*,*) "3 Error function (transformed)"
            write(*,"(a)") " Note: 2 and 3 have very similar decaying character and computational cost, see Section 3.300.1 of Multiwfn manual"
            read(*,*) ismoothmethod
            if (ismoothmethod==1) then
                write(*,"(a)") " Set full width at half maximum (FWHM) of Gaussian function. If inputting for example 1.8, &
                &then the FWHM will be 1.8 times of van der Waals radius of corresponding atom"
                write(*,*) "Hint: Usually the value should be <=2.0"
                read(*,*) Gauss_radmulti
            else if (ismoothmethod==2) then
                write(*,*) "Input number of iterations of Becke function, e.g. 2"
                write(*,"(a)") " Hint: Should be >=0. The smaller the number, the smoother the surface, &
                &but the farther region an atom will affect and thus more artificial it is. Usually 1 is used"
                read(*,*) nBeckeiter
            else if (ismoothmethod==3) then
                write(*,*) "Input scale factor of the error function, e.g. 0.3"
                write(*,"(a)") " Hint: The larger the value, the smoother the surface, &
                &but the farther region an atom will affect and thus more artificial it is. Usually 1.0 is a good compromise"
                read(*,*) erfscl
            end if
        else if (isel==5) then
            if (iclosebound==1) then
                iclosebound=0
            else
                iclosebound=1
            end if
        else if (isel==6) then
            write(*,*) "Input scale factor for vdW radii, e.g. 1.8"
            write(*,*) "Note: This setting does not affect smoothed grid data"
            read(*,*) sclrad
        end if
    end do

    !Set grid
    write(*,*) "Input X, Y, Z of origin of grid data in Angstrom, e.g. 0.3,4.5,0"
    write(*,*) "If press ENTER button directly, (0,0,0) will be used"
    read(*,"(a)") c80tmp
    if (c80tmp==" ") then
        orgx=0;orgy=0;orgz=0
    else
        read(c80tmp,*) orgx,orgy,orgz
        orgx=orgx/b2a
        orgy=orgy/b2a
        orgz=orgz/b2a
    end if
    write(*,*) "Input lengths of the three sides of the grid data range in Angstrom"
    write(*,*) "For example, 31.06,31.15,31.092"
    if (ifPBC==3) write(*,*) "If press ENTER button directly, length of three sides of the cell will be used"
    read(*,"(a)") c80tmp
    if (c80tmp==" ") then
        v1len=dsqrt(sum(cellv1**2))
        v2len=dsqrt(sum(cellv2**2))
        v3len=dsqrt(sum(cellv3**2))
    else
        read(c80tmp,*) v1len,v2len,v3len
        v1len=v1len/b2a
        v2len=v2len/b2a
        v3len=v3len/b2a
    end if
    write(*,*) "Input grid spacing in Angstrom, e.g. 0.2"
    write(*,*) "If press ENTER button directly, 0.25 Angstrom will be used"
    write(*,"(a)") " Note: The smaller the value, the more accurate the result and the smoother of the isosurface, but the higher the computational cost"
    read(*,"(a)") c80tmp
    if (c80tmp==" ") then
        grdspc=0.25D0
    else
        read(c80tmp,*) grdspc
    end if
    grdspc=grdspc/b2a
    nx=nint(v1len/grdspc)
    ny=nint(v2len/grdspc)
    nz=nint(v3len/grdspc)
    !Marginally re-adjust grid spacing so that the number of grids could be integer
    grdspcv1=v1len/(nx-1)
    grdspcv2=v2len/(ny-1)
    grdspcv3=v3len/(nz-1)
    if (ifPBC==3) then
        gridv1(:)=cellv1(:)/dsqrt(sum(cellv1**2))*grdspcv1
        gridv2(:)=cellv2(:)/dsqrt(sum(cellv2**2))*grdspcv2
        gridv3(:)=cellv3(:)/dsqrt(sum(cellv3**2))*grdspcv3
    else
        gridv1(:)=(/ grdspcv1,0D0,0D0 /)
        gridv2(:)=(/ 0D0,grdspcv2,0D0 /)
        gridv3(:)=(/ 0D0,0D0,grdspcv3 /)
    end if
    call getgridend
	write(*,"(' Coordinate of origin in X,Y,Z is   ',3f12.6,' Angs')") orgx*b2a,orgy*b2a,orgz*b2a
	write(*,"(' Coordinate of end point in X,Y,Z is',3f12.6,' Angs')") endx*b2a,endy*b2a,endz*b2a
	write(*,"(' Grid vector 1 in X,Y,Z is',3f10.6,' Angs, norm:',f10.6)") gridv1*b2a,dsqrt(sum(gridv1**2))*b2a
	write(*,"(' Grid vector 2 in X,Y,Z is',3f10.6,' Angs, norm:',f10.6)") gridv2*b2a,dsqrt(sum(gridv2**2))*b2a
	write(*,"(' Grid vector 3 in X,Y,Z is',3f10.6,' Angs, norm:',f10.6)") gridv3*b2a,dsqrt(sum(gridv3**2))*b2a
	write(*,"(' Number of points in three directions is',3i5,'  Total:',i12)") nx,ny,nz,nx*ny*nz

    call walltime(iwalltime1)
    allocate(cubmat(nx,ny,nz))
    if (ismooth==1) allocate(cubmat_smooth(nx,ny,nz))
    cubmat=1 !Free region has value of 1, occupied region has value of 0
    cubmat_smooth=1
    write(*,*)
    write(*,*) "Calculating, please wait..."
    ifinish=0
    !$OMP PARALLEL DO SHARED(cubmat,cubmat_smooth,ifinish) PRIVATE(i,j,k,tmpx,tmpy,tmpz,iatm,atmvdwr,sclvdwr,xyzA,xyzB,dist,tmpval,parmc,iter,tmps) schedule(dynamic) NUM_THREADS(nthreads)
    do k=1,nz
	    do j=1,ny
		    do i=1,nx
                call getgridxyz(i,j,k,tmpx,tmpy,tmpz)
                do iatm=1,ncenter
                    atmvdwr=vdwr(a(iatm)%index)
                    sclvdwr=sclrad*atmvdwr
                    if (iPBC==1) then
                        xyzA(1)=tmpx
                        xyzA(2)=tmpy
                        xyzA(3)=tmpz
                        xyzB(1)=a(iatm)%x
                        xyzB(2)=a(iatm)%y
                        xyzB(3)=a(iatm)%z
                        call nearest_dist(xyzA,xyzB,dist)
                    else
                        dist=dsqrt((tmpx-a(iatm)%x)**2+(tmpy-a(iatm)%y)**2+(tmpz-a(iatm)%z)**2)
                    end if
                    if (dist<sclvdwr) then
                        cubmat(i,j,k)=0
                        if (ismooth==0) exit
                    end if
                    !Generate smoothed grid data
                    if (ismooth==1) then
                        if (ismoothmethod==1) then !Use (unnormalized) Gaussian function to smooth, namely broadening atoms as Gaussian distributions
                            !When atoms are very crowd, e.g. C60 .cif, the smoothed function will be negative everywhere, because Gaussian is too extent
                            !If FWHM = 2*atmvdwr, the value of Gaussian at atmvdwr is 0.5
                            if (dist>3*atmvdwr*(Gauss_radmulti/2)) cycle !Ignore very far atom from this point. This was found to be very safe
                            tmpval=switch_Gauss(dist,Gauss_radmulti*atmvdwr)
                        else if (ismoothmethod==2) then !Use Becke switching function for smoothing, vdW radius position corresponds to 0.5
                            if (dist>2*atmvdwr) cycle !Ignore very far atom from this point. This was found to be very safe
                            tmpval=switch_Becke(dist,atmvdwr,nBeckeiter)
                        else if (ismoothmethod==3) then !Use switching function based on error function for smoothing
                            if (dist>2*atmvdwr) cycle
                            tmpval=switch_erf(dist,atmvdwr,erfscl)
                        end if
                        cubmat_smooth(i,j,k)=cubmat_smooth(i,j,k)-tmpval
                    end if
                end do
		    end do
	    end do
        !$OMP CRITICAL
	    ifinish=ifinish+1
        call showprog(ifinish,nz)
        !$OMP END CRITICAL
    end do
    !$OMP END PARALLEL DO

    where(cubmat_smooth<0) cubmat_smooth=0

    !Calculate free volume. Strickly speaking, center of grid should be used to determine occupancy status, however for simplicity,
    !we do below way, corresponding to use one vertex of a grid to determine occupancy
    call calc_dvol(dvol)
    freevol=sum(cubmat(1:nx-1,1:ny-1,1:nz-1))*dvol*b2a**3
    voltot=(nx-1)*(ny-1)*(nz-1)*dvol*b2a**3
    write(*,"(' Volume of entire box:',f12.3,' Angstrom^3')") voltot
    write(*,"(' Free volume:',f12.3,' Angstrom^3, corresponding to',f8.2,' % of whole space')") freevol,freevol/voltot*100

    call walltime(iwalltime2)
    write(*,"(/,' Calculation took up time',i10,' s')") iwalltime2-iwalltime1

    !Set value of boundary grids to make isosurface map close
    if (iclosebound==1) then
        !XY layers
        do i=1,nx
            do j=1,ny
                cubmat(i,j,1)=0
                cubmat(i,j,nz)=0
                if (ismooth==1) then
                    cubmat_smooth(i,j,1)=0
                    cubmat_smooth(i,j,nz)=0
                end if
            end do
        end do
        !XZ layers
        do i=1,nx
            do k=1,nz
                cubmat(i,1,k)=0
                cubmat(i,ny,k)=0
                if (ismooth==1) then
                    cubmat_smooth(i,1,k)=0
                    cubmat_smooth(i,ny,k)=0
                end if
            end do
        end do
        !YZ layers
        do j=1,ny
            do k=1,nz
                cubmat(1,j,k)=0
                cubmat(nx,j,k)=0
                if (ismooth==1) then
                    cubmat_smooth(1,j,k)=0
                    cubmat_smooth(nx,j,k)=0
                end if
            end do
        end do
    end if

    idrawmol=1
    ishowatmlab=0
    ishowaxis=0
    sur_value=0.5D0
    do while(.true.)
        write(*,*)
        write(*,*) "                     ------- Post-processing menu -------"
        write(*,*) "0 Return"
        write(*,*) "1 Visualize isosurface of raw free region"
        write(*,*) "2 Export raw grid data as free_prim.cub in current folder"
        if (ismooth==1) then
            write(*,*) "3 Visualize isosurface of smoothed free region"
            write(*,*) "4 Export smoothed grid data as free_smooth.cub in current folder"
        end if
        read(*,*) isel
        if (isel==0) then
            deallocate(cubmat)
            if (ismooth==1) deallocate(cubmat_smooth)
            exit
        else if (isel==1) then
            call drawisosurgui(1)
        else if (isel==2) then
            open(10,file="free_prim.cub",status="replace")
            call outcube(cubmat,nx,ny,nz,orgx,orgy,orgz,gridv1,gridv2,gridv3,10)
            close(10)
            write(*,"(' Done! Grid data has been exported to free_prim.cub in current folder')")
        else if (isel==3) then
            allocate(cubmattmp(nx,ny,nz))
            cubmattmp=cubmat
            cubmat=cubmat_smooth
            call drawisosurgui(1)
            cubmat=cubmattmp
            deallocate(cubmattmp)
        else if (isel==4) then
            open(10,file="free_smooth.cub",status="replace")
            call outcube(cubmat_smooth,nx,ny,nz,orgx,orgy,orgz,gridv1,gridv2,gridv3,10)
            close(10)
            write(*,"(' Done! Grid data has been exported to free_smooth.cub in current folder')")
        end if
    end do
end do
end subroutine



!!------- Module used by fitatmdens and related routines
module fitatmdens_mod
real*8,allocatable :: radr(:),radrho(:) !Radial distance and sphericallized density
integer :: ifittype=2 !=1: Minimize absolute error, =2: Minimize relative error, =3: Minimize RDF error
integer :: ifunctype=1 !=1: STO, =2: GTF
integer,parameter :: maxfitfunc=1000 !Maximum number of fitting functions
real*8 exp_fit(maxfitfunc) !If exponents are requested to be fixed, use this array to pass exponents to the calculation routine
integer :: ifixexp=0 !=0: Fit both coefficients and exponents, =1: Fix exponents unchanged
integer :: nfitfunc=0 !Number of STO/GTF used for fitting
end module

!!------------ Use Levenberg-Marquardt algorithm to fit sphericallized atomic radial density as multiple STOs or GTFs
subroutine fitatmdens
use defvar
use fitatmdens_mod
use functions
use util
use plot
implicit real*8 (a-h,o-z)
character(len=3) :: funclab(2)=(/ "STO","GTF" /)
character clegend*80,c200tmp*200,c80tmp*80
real*8 parm(maxfitfunc*2) !Up to maxfitfunc fitting functions. The first half is coefficient, the latter half is exponents
real*8,allocatable :: fiterr(:),fitrho(:) !Fitting error and fitted density at each fitting point
integer :: npoint_CB=0
real*8,allocatable :: radr_CB(:),radw_CB(:),rho_CB(:) !Position, weight and sphericalized density at second kind Gauss-Chebyshev points
real*8 :: tol=1D-5 !Fitting tolerance. Should not be too small, otherwise it is too difficult to converge until reach maximum of function calls
integer :: iscale=1 !=1: Scale coefficients so that integral equals actual number of electrons, =0: Do not scale
integer :: isort=1,idelredun=1
external :: atmdens_fiterr
integer,parameter :: nsphpt=170 !Number of points used to calculate sphericalized radial density
real*8 potx(nsphpt),poty(nsphpt),potz(nsphpt),potw(nsphpt)
integer seqidx(maxfitfunc)
integer,allocatable :: tmpidxarr(:)
real*8,allocatable :: tmpvalarr(:)

if (ncenter/=1.or.a(1)%x/=0.or.a(1)%y/=0.or.a(1)%z/=0) then
    write(*,*) "Error: In order to use this function, there must be only one atom and at (0,0,0) point!"
    write(*,*) "Press ENTER button to return"
    read(*,*)
end if

maxcall=10000
expcutoff=1 !Disable exponent truncation
radstep=0.001D0/b2a
npoint=4000
!radstep=0.002D0/b2a
!npoint=2000
call delvirorb(1)
call gen_GTFuniq(0) !Generate unique GTFs, for faster evaluation in orbderv

do while(.true.)
    write(*,*)
    write(*,*) "--------------- Fitting atomic radial density as STOs or GTFs ---------------"
    write(*,*) "0 Return"
    write(*,*) "1 Start fitting"
    write(*,"(a,a)") " 2 Switch type of fitting functions, current: ",funclab(ifunctype)
    write(*,*) "3 Check or set initial guess of coefficients and exponents"
    write(*,"(a,1PE10.2)") " 4 Set fitting tolerance, current:",tol
    write(*,"(a,i5)") " 5 Set number of evenly placed fitting points, current:",npoint
    write(*,"(a,f6.3,' Angstrom')") " 6 Set spacing between fitting points, current:",radstep*b2a
    if (iscale==0) write(*,*) "7 Toggle scaling coefficients to actual number of electrons, current: No"
    if (iscale==1) write(*,*) "7 Toggle scaling coefficients to actual number of electrons, current: Yes"
    if (ifittype==1) write(*,*) "8 Select fitting type, current: Minimizing absolute error"
    if (ifittype==2) write(*,*) "8 Select fitting type, current: Minimizing relative error"
    if (ifittype==3) write(*,*) "8 Select fitting type, current: Minimizing RDF error"
    if (ifixexp==0) write(*,*) "9 Toggle fixing exponents, current: No"
    if (ifixexp==1) write(*,*) "9 Toggle fixing exponents, current: Yes"
    if (isort==0) write(*,*) "10 Toggle sorting functions according to exponents, current: No"
    if (isort==1) write(*,*) "10 Toggle sorting functions according to exponents, current: Yes"
    if (idelredun==0) write(*,*) "11 Toggle removing redundant fitting functions, current: No"
    if (idelredun==1) write(*,*) "11 Toggle removing redundant fitting functions, current: Yes"
    write(*,"(a,i4)") " 12 Set number of second kind Gauss-Chebyshev fitting points, current:",npoint_CB
    write(*,"(a,i10)") " 13 Set maximum number of function calls, current:",maxcall
    read(*,*) isel
    
    if (isel==0) then
        call del_GTFuniq !Destory unique GTF informtaion
	    call delvirorb_back(1)
        return
    else if (isel==2) then
        if (ifunctype==1) then
            ifunctype=2
        else
            ifunctype=1
        end if
    else if (isel==3) then
        do while(.true.)
            if (nfitfunc>0) then
                write(*,*)
                write(*,*) "Current initial guess:"
                write(*,*) "           Coefficient       Exponent"
                do ifunc=1,nfitfunc
                    write(*,"(1x,a,i3,':',2(1PE16.6))") funclab(ifunctype),ifunc,parm(ifunc),parm(nfitfunc+ifunc)
                end do
            else
                write(*,*) "Note: Fitting functions have not been set"
            end if
            write(*,*)
            write(*,*) "0 Return"
            write(*,*) "1 Load initial guess from text file"
            write(*,*) "  Prebuilt settings:"
            write(*,*) "2 Crude fitting by a few STOs with variable exponents"
            write(*,*) "3 Ideal fitting by 30 GTFs with fixed exponents"
            write(*,*) "4 Fine fitting by 15 GTFs with variable exponents"
            write(*,*) "5 Fine fitting by 10 GTFs with variable exponents"
            !write(*,*) "6 Set initial guess as ""fine fitting by 20 GTFs with variable exponents"""
            !GTF with variable exponents higher than 15 is not a good idea, it is extremely expensive &
            !and often the lmdif1 routine returns unoptimized result or convergence tolerance cannot be reached, &
            !and the result is never detectably better than 15 GTFs
            write(*,*) "7 Relatively fine fitting by no more than 10 GTFs with variable exponents"
            write(*,*) "Hint: Accuracy & number of functions: 3>4>5>7>2"
            if (nfitfunc>0) write(*,*) "10 Combine two fitting functions together"
            read(*,*) isel2
            
            if (isel2==0) then
                exit
            else if (isel2==1) then
                write(*,"(/,a)") " Input path of the text file containing initial guess of coefficients and exponents, e.g. C:\Popipa.txt"
                do while(.true.)
                    read(*,"(a)") c200tmp
	                inquire(file=c200tmp,exist=alive)
	                if (alive) exit
	                write(*,*) "Cannot find the file, input again!"
                end do
                open(10,file=c200tmp,status="old")
                nfitfunc=totlinenum(10,1)
                if (nfitfunc>maxfitfunc) then
                    write(*,"(' Error: Number of fitting functions should not exceed',i6)") maxfitfunc
                    write(*,*) "Press ENTER button to cancel loading"
                    read(*,*)
                else
                    do ifunc=1,nfitfunc
                        read(10,*) parm(ifunc),parm(nfitfunc+ifunc)
                    end do
                end if
                close(10)
            else if (isel2==2) then !Initial guess of few STOs
                ifixexp=0
                ifunctype=1
                idelredun=1
                if (a(1)%index<=2) then
                    nfitfunc=1
                    parm(1)=1D0
                    parm(2)=2D0
                else if (a(1)%index<=10) then !For second row, using more STOs does not improve result
                    nfitfunc=2
                    parm(1:nfitfunc)=(/ 100,1 /)
                    parm(nfitfunc+1:2*nfitfunc)=(/ 10,2 /)
                else if (a(1)%index<=36) then
                    !nfitfunc=3 !Qualtiy is not as good as nfitunc=4
                    !parm(1:nfitfunc)=(/ 1000,100,1 /)
                    !parm(nfitfunc+1:2*nfitfunc)=(/ 20,5,1 /)
                    nfitfunc=4 !For Mn, this setting may result in negative value at some points
                    parm(1:nfitfunc)=(/ 1000,300,20,1 /)
                    parm(nfitfunc+1:2*nfitfunc)=(/ 27,9,3,1 /)
                else
                    nfitfunc=6
                    do ifunc=nfitfunc,1,-1
                        parm(ifunc)=1*15**(ifunc-1)
                    end do
                    do ifunc=1,nfitfunc
                        parm(nfitfunc+ifunc)=0.5*3**(ifunc)
                    end do
                end if
            else if (isel2==3) then
                ifixexp=1
                ifunctype=2
                nfitfunc=30
                idelredun=1
                do ifunc=1,nfitfunc
                    !parm(nfitfunc+ifunc)=0.1D0*2D0**(ifunc-1) !Using this is safer, but tail cannot be represented as well as below setting
                    parm(nfitfunc+ifunc)=0.05D0*2D0**(ifunc-1)
                end do
                parm(1:nfitfunc)=1
            else if (isel2==4.or.isel2==5.or.isel2==6) then
                ifixexp=0
                ifunctype=2
                idelredun=1
                if (isel2==4) then
                    nfitfunc=15
                    do ifunc=1,nfitfunc
                        parm(nfitfunc+ifunc)=0.1D0*2D0**(ifunc-1)
                    end do
                else if (isel2==5) then
                    nfitfunc=10
                    do ifunc=1,nfitfunc
                        parm(nfitfunc+ifunc)=0.1D0*2.5D0**(ifunc-1)
                    end do
                !else if (isel2==6) then
                !    nfitfunc=20
                !    do ifunc=1,nfitfunc
                !        parm(nfitfunc+ifunc)=0.05D0*1.6D0**(ifunc-1)
                !    end do
                end if
                parm(1:nfitfunc)=1
                tol=1E-4 !Use more loose tolerance than default make convergence easier while the quality is not detectably lowered
            else if (isel2==7) then !Initial guess of few GTFs
                ifixexp=0
                ifunctype=2
                idelredun=1
                if (a(1)%index<=18) then
                    nfitfunc=6
                    do ifunc=1,nfitfunc
                        parm(nfitfunc+ifunc)=0.15D0*2.5D0**(ifunc-1)
                    end do
                else
                    nfitfunc=10
                    do ifunc=1,nfitfunc
                        parm(nfitfunc+ifunc)=0.1D0*2.5D0**(ifunc-1)
                    end do
                end if
                parm(1:nfitfunc)=1
            else if (isel2==10) then
                write(*,"(a)") " Input indices of the functions to combine (e.g. 1,3), whose average exponent will be taken as the new exponent, &
                &and their coefficients will be summed up"
                read(*,*) ifunc1,ifunc2
                parm(ifunc1)=parm(ifunc1)+parm(ifunc2)
                parm(nfitfunc+ifunc1)=(parm(nfitfunc+ifunc1)+parm(nfitfunc+ifunc2))/2
                parm(ifunc2:ifunc2+2*nfitfunc)=parm(ifunc2+1:ifunc2+2*nfitfunc+1)
                nfitfunc=nfitfunc-1
                parm(nfitfunc+ifunc2:nfitfunc+ifunc2+nfitfunc)=parm(nfitfunc+ifunc2+1:nfitfunc+ifunc2+1+nfitfunc)
                write(*,*) "Done!"
            end if
        end do
        maxcall=10000*2*nfitfunc
    else if (isel==4) then
        write(*,*) "Input fitting tolerance, e.g. 1E-7"
        write(*,*) "The smaller the value, the better the fitting accuracy while higher the cost"
        read(*,*) tol
    else if (isel==5) then
        write(*,*) "Input number of fitting points, e.g. 300"
        read(*,*) npoint
    else if (isel==6) then
        write(*,*) "Input spacing between fitting points (in Angstrom), e.g. 0.02"
        read(*,*) radstep
        radstep=radstep/b2a
    else if (isel==7) then
        if (iscale==1) then
            iscale=0
        else
            iscale=1
        end if
    else if (isel==8) then
        write(*,*) "1 Minimizing absolute error"
        write(*,*) "2 Minimizing relative error"
        write(*,*) "3 Minimizing radial distribution function (RDF) error"
        read(*,*) ifittype
    else if (isel==9) then
        if (ifixexp==1) then
            ifixexp=0
        else
            ifixexp=1
        end if
    else if (isel==10) then
        if (isort==1) then
            isort=0
        else
            isort=1
        end if
    else if (isel==11) then
        if (idelredun==1) then
            idelredun=0
        else
            idelredun=1
        end if
    else if (isel==12) then
        write(*,*) "Set the number of second kind Gauss-Chebyshev points used in fitting, e.g. 80"
        write(*,*) "If input 0, then this kind of points will not be included in fitting"
        read(*,*) npoint_CB
    else if (isel==13) then
        write(*,*) "Input maximum number of function calls, e.g. 300000"
        write(*,"(a)") " Note: If the error minimization does not converge when reaches this condition, the minimization will stop and unconverged result will be reported"
        read(*,*) maxcall
    else if (isel==1) then !Do fitting
    
        if (nfitfunc==0) then
            write(*,*) "Error: You should use option 3 to set initial guess of fitting functions first!"
            write(*,*) "Press ENTER button to return"
            read(*,*)
            cycle
        end if
    
        !Output initial guess
        write(*,*) "Initial guess of fitting functions:"
        write(*,*) "           Coefficient       Exponent"
        do ifunc=1,nfitfunc
            write(*,"(1x,a,i3,':',2(1PE16.6))") funclab(ifunctype),ifunc,parm(ifunc),parm(nfitfunc+ifunc)
        end do
        write(*,*)
        
        !Calculate actual sphericalized radial density at evenly distributed fitting points
        allocate(radr(npoint),radrho(npoint),fiterr(npoint),fitrho(npoint))
        write(*,*) "Calculating sphericalized radial density..."
        call Lebedevgen(nsphpt,potx,poty,potz,potw)
        !$OMP PARALLEL DO SHARED(radr,radrho) PRIVATE(ipt,tmpdens,isph,xtmp,ytmp,ztmp) schedule(dynamic) NUM_THREADS(nthreads)
        do ipt=1,npoint
            radr(ipt)=radstep*ipt
	        tmpdens=0
	        do isph=1,nsphpt
		        xtmp=potx(isph)*radr(ipt)
		        ytmp=poty(isph)*radr(ipt)
		        ztmp=potz(isph)*radr(ipt)
		        tmpdens=tmpdens+fdens(xtmp,ytmp,ztmp)*potw(isph)
	        end do
            radrho(ipt)=tmpdens
        end do
        !$OMP END PARALLEL DO
        
        !Take second kind Gauss-Chebyshev fitting points into account
        if (npoint_CB>0) then
            allocate(radr_CB(npoint_CB),radw_CB(npoint_CB),rho_CB(npoint_CB))
            !Calculate density at second kind Gauss-Chebyshev points
            parmbk=1D0
            do i=1,npoint_CB !Combine spherical point&weights with second kind Gauss-Chebyshev method for radial part
	            radx=cos(i*pi/(npoint_CB+1))
	            radr_CB(i)=(1+radx)/(1-radx)*parmbk !Becke transform
	            radw_CB(i)=2*pi/(npoint_CB+1)*parmbk**3 *(1+radx)**2.5D0/(1-radx)**3.5D0 *4*pi
            end do
            !$OMP PARALLEL DO SHARED(rho_CB) PRIVATE(ipt,tmpdens,isph,xtmp,ytmp,ztmp) schedule(dynamic) NUM_THREADS(nthreads)
            do ipt=1,npoint_CB
	            tmpdens=0
	            do isph=1,nsphpt
		            xtmp=potx(isph)*radr_CB(ipt)
		            ytmp=poty(isph)*radr_CB(ipt)
		            ztmp=potz(isph)*radr_CB(ipt)
		            tmpdens=tmpdens+fdens(xtmp,ytmp,ztmp)*potw(isph)
	            end do
                rho_CB(ipt)=tmpdens
            end do
            !$OMP END PARALLEL DO
            !Merge second kind Gauss-Chebyshev points into fitting points
            nadd=(count(radr_CB<(10/b2a))) !Ignore points farther than 10 Angstrom, their densities are negligible
            allocate(tmpvalarr(npoint))
            tmpvalarr=radr
            deallocate(radr);allocate(radr(npoint+nadd))
            radr(1:npoint)=tmpvalarr
            tmpvalarr=radrho
            deallocate(radrho);allocate(radrho(npoint+nadd))
            radrho(1:npoint)=tmpvalarr
            do ipt=1,npoint_CB !Combine spherical point&weights with second kind Gauss-Chebyshev method for radial part
                if (radr_CB(ipt)>10/b2a) cycle !Ignore > 10 Angstrom points
                npoint=npoint+1
	            radr(npoint)=radr_CB(ipt)
                radrho(npoint)=rho_CB(ipt)
            end do
            deallocate(fitrho,fiterr)
            allocate(fitrho(npoint),fiterr(npoint))
            !Sort according to r
            allocate(tmpidxarr(npoint))
            forall(i=1:npoint) tmpidxarr(i)=i
            call sortr8(radr,list=tmpidxarr)
            fitrho(:)=fitrho(tmpidxarr(:))
            radrho(:)=radrho(tmpidxarr(:))
            deallocate(tmpvalarr,tmpidxarr)
        end if
        
        !!!!!! Start fitting !!!!!!
        nparm=nfitfunc*2
        write(*,"(/,' Maximum number of function calls:',i8)") maxcall
        write(*,"(' Convergence tolerance:',f16.8)") tol
        if (ifixexp==1) write(*,*) "Exponents are kept fixed as requested"
        if (ifittype==1) write(*,*) "Fitting type: Minimizing absolute error"
        if (ifittype==2) write(*,*) "Fitting type: Minimizing of relative error"
        if (ifittype==3) write(*,*) "Fitting type: Minimizing radial distribution function error"
        write(*,*) "Fitting via Levenberg-Marquardt algorithm..."
        write(*,*)
        if (idelredun==0) then !Simple fitting
            if (ifixexp==0) then !Fit both coefficients and exponents
                call lmdif1(atmdens_fiterr,npoint,nparm,parm(1:nparm),fiterr,tol,maxcall,info)
            else !Do not fit exponents but keep initial values
                exp_fit(1:nfitfunc)=parm(nfitfunc+1:nparm)
                call lmdif1(atmdens_fiterr,npoint,nfitfunc,parm(1:nfitfunc),fiterr,tol,maxcall,info)
            end if
        else if (idelredun==1) then !Fitting with automatical removal of redundant fitting functions
            nremove=0
            do while(.true.) !Repeat until no function is to be removed
                if (ifixexp==0) then !Fit both coefficients and exponents
                    call lmdif1(atmdens_fiterr,npoint,nparm,parm(1:nparm),fiterr,tol,maxcall,info)
                else !Do not fit exponents but keep initial values
                    exp_fit(1:nfitfunc)=parm(nfitfunc+1:nparm)
                    call lmdif1(atmdens_fiterr,npoint,nfitfunc,parm(1:nfitfunc),fiterr,tol,maxcall,info)
                end if
                iremove=0
                !Remove redundant fitting functions according to exponent and coefficient, adapted according to the ChkRed routine in denfit.f90 in molden2aim
                do ifunc=1,nfitfunc
                    coefftmp=parm(ifunc)
                    exptmp=parm(nfitfunc+ifunc)
                    if ((exptmp>1D5.and.abs(coefftmp)<5).or.(exptmp<3.and.abs(coefftmp)<1D-4)) then
                        iremove=ifunc
                        exit
                    end if    
                end do
                !Remove redundant fitting function having maximum negative contribution if this point has negative fitted density
                if (iremove==0) then
                    do ipt=1,npoint_CB+2*npoint
                        if (ipt<=npoint_CB) then !Using second kind Gauss-Chebyshev part of fitting points to check
                            rtmp=radr_CB(ipt)
                        else !Use double dense grids including r=0 to check. The evenly distributed fitting points are subset of this set
                            rtmp=radstep/2*(ipt-npoint_CB-1)
                        end if
                        contrimin=0
                        tmpval=0
                        imin=0
                        do ifunc=1,nfitfunc
                            coeff=parm(ifunc)
                            expon=parm(nfitfunc+ifunc)
                            if (ifunctype==1) then !STO
                                contrival=coeff*exp(-expon*rtmp)
                            else if (ifunctype==2) then !GTF
                                contrival=coeff*exp(-expon*rtmp**2)
                            end if
                            tmpval=tmpval+contrival
                            if (ifunc==1) then
                                imin=1
                                contrimin=contrival
                            else
                                if (contrival<contrimin) then
                                    imin=ifunc
                                    contrimin=contrival
                                end if
                            end if
                        end do
                        if (tmpval<0) then
                            iremove=imin
                            write(*,"(a,f8.4,a)") " Negative fitted density is found at r=",rtmp*b2a," Angstrom"
                            exit
                        end if
                    end do
                end if
                !Check if variation of fitted density is monotonically decrease. If not, the function with largest exponent may be harmful and should be removed
                !Use double dense grid to perform check 
                if (iremove==0) then
                    do ipt=1,npoint
                        rtmp=radstep/2*(ipt-1)
                        rhotmp=calcfitdens(rtmp,nparm,parm(1:nparm))
                        if (ipt==1) then
                            rhoold=rhotmp
                            cycle
                        else
                            if (rhotmp>rhoold) then !Function is increased with increasing r
                                write(*,"(a,f8.4,a)") " Fitted density is not monotonically decreased at r=",rtmp*b2a," Angstrom"
                                iremove=maxloc(parm(nfitfunc+1:nparm),dim=1)
                                exit
                            else
                                rhoold=rhotmp
                            end if
                        end if
                    end do
                end if
                if (iremove==0) then
                    exit
                else
                    write(*,"(' Delete redundant function (coeff=',1PE12.5,' exp=',1PE12.5,'), refitting...')") parm(iremove),parm(nfitfunc+iremove)
                    parm(nfitfunc+iremove:nfitfunc+nfitfunc-1)=parm(nfitfunc+iremove+1:nfitfunc+nfitfunc)
                    parm(iremove:nfitfunc+nfitfunc-2)=parm(iremove+1:nfitfunc+nfitfunc-1)
                    nfitfunc=nfitfunc-1
                    nparm=nfitfunc*2
                    nremove=nremove+1
                end if
            end do
            if (nremove==0) then
                write(*,*) "No redundant fitting functions were found"
            else
                write(*,"(' Totally',i3,' redundant fitting functions have been eliminated')") nremove
            end if
            write(*,*)
        end if
        
        !Output fitting status
        if (info==1.or.info==2.or.info==3) then
            write(*,*) "Fitting has successfully finished!"
        else if (info==5) then
            write(*,"(a,i7)") " Warning: Convergence tolerance has not met while the maximum number of function calls has reached",maxcall
        else if (info==6.or.info==7) then
            write(*,*) "Error: Tolerance is too small, unable to reach the tolerance!"
        end if
        
        !Sort according to exponents from small to large
        if (isort==1) then
            write(*,*) "Sorting fitting functions according to their exponents..."
            forall(i=1:maxfitfunc) seqidx(i)=i
            call sortr8(parm(nfitfunc+1:nparm),list=seqidx(1:nfitfunc))
            parm(1:nfitfunc)=parm(seqidx(1:nfitfunc))
        end if
        
        !Check integral and scale
        rhoint=fitdensint(100,nparm,parm(1:nparm))
        write(*,"(/,' Integral of fitted density calculated using 100 points:',f14.8)") rhoint
        if (iscale==1) then !Scaling fitted coefficients to actual number of electrons
            write(*,"(' Fitted coefficients are scaled by',f16.8)") nelec/rhoint
            parm(1:nfitfunc)=parm(1:nfitfunc)/rhoint*nelec
        end if
        
        !Show final fitted parameters
        write(*,*)
        if (iscale==0) write(*,*) "Fitted parameters (a.u.):"
        if (iscale==1) write(*,*) "Fitted parameters (a.u.) after scaling:"
        write(*,*) "           Coefficient       Exponent"
        do ifunc=1,nfitfunc
            write(*,"(1x,a,i3,':',2(1PE16.6))") funclab(ifunctype),ifunc,parm(ifunc),parm(nfitfunc+ifunc)
        end do
        write(*,*)
        
        !Error statistics
        call calcfitdens_arr(npoint,nparm,parm(1:nparm),fitrho) !Calculate fitted density at fitting points using final (may be scaled) parameters
        write(*,"(' RMSE of fitting error at all points:',f20.6,' a.u.^2')") dsqrt(sum((fitrho-radrho)**2)/npoint)
	    pearsoncoeff=covarray(radrho,fitrho)/stddevarray(radrho)/stddevarray(fitrho)
	    write(*,"(2(a,f12.6))") " Pearson correlation coefficient r:",pearsoncoeff,"  r^2:",pearsoncoeff**2
        if (any(fitrho<0)) write(*,"(/,a)") " Warning: Fitted density at one or more fitting points is negative!"
        
        do while(.true.)
            write(*,*)
            write(*,*) "       -------------------- Quality check & Others --------------------"
            write(*,*) "-2 Export fitted function parameters to fitparm.txt in current folder"
            write(*,*) "-1 Print fitted function parameters again"
            write(*,*) "0 Return"
            write(*,*) "1 Print actual&fitted density and error at fitting points on screen"
            write(*,*) "2 Export actual&fitted density and error at fitting points to radfit.txt"
            write(*,*) "3 Visualize actual density and fitted density curves using logarithmic scaling"
            write(*,*) "4 Visualize actual density and fitted density curves using linear scaling"
            write(*,"(a)") " 5 Export fitted density from 0 to 10 Angstrom with double dense grid to fitdens.txt in current folder"
            write(*,*) "6 Check integral of fitted density"
            write(*,*) "7 Check fitted density at a given radial distance"
            write(*,*) "8 Output coefficients and exponents as Fortran code to a .txt file" !For my personal use
            read(*,*) isel2
            if (isel2==0) then
                exit
            else if (isel2==2) then
                open(10,file="fitparm.txt",status="replace")
                do ifunc=1,nfitfunc
                    write(10,"(2(1PE16.6))") parm(ifunc),parm(nfitfunc+ifunc)
                end do
                close(10)
                write(*,*) "Done! fitparm.txt has been exported in current folder"
                write(*,*) "Column 1: Coefficients (a.u.)"
                write(*,*) "Column 2: Exponents (a.u.)"
            else if (isel2==-1) then
                write(*,*) "Note: Units are in a.u."
                write(*,*) "           Coefficient       Exponent"
                do ifunc=1,nfitfunc
                    write(*,"(1x,a,i3,':',2(1PE16.6))") funclab(ifunctype),ifunc,parm(ifunc),parm(nfitfunc+ifunc)
                end do
            else if (isel2==1) then
                write(*,"(a)") " Radial distance (Angstrom), actual density (a.u.), &
                &difference between fitted and actual density (a.u.) as well as relative difference"
                do ipt=1,npoint
                    write(*,"(' #',i5,'  r:',f8.5,'  rho:',f18.8,'  Diff:',f16.8,' (',f8.2,' %)')") &
                    ipt,radr(ipt)*b2a,radrho(ipt),fitrho(ipt)-radrho(ipt),(fitrho(ipt)-radrho(ipt))/radrho(ipt)*100
                end do
            else if (isel2==2) then
                open(10,file="radfit.txt",status="replace")
                do ipt=1,npoint
                    write(10,"(f8.4,3f20.10)") radr(ipt)*b2a,radrho(ipt),fitrho(ipt),fitrho(ipt)-radrho(ipt)
                end do
                close(10)
                write(*,*)
                write(*,*) "Data has been exported to radfit.txt in current folder. Content:"
                write(*,*) "Column 1: Radial distance (Angstrom)"
                write(*,*) "Column 2: Actual density (a.u.)"
                write(*,*) "Column 3: Fitted density (a.u.)"
                write(*,*) "Column 4: Fitting error (a.u.)"
            else if (isel2==3.or.isel2==4) then
				call METAFL('xwin')
				call window(100,0,1200,720)
				call SCRMOD('REVERSE')
				CALL PAGE(3000,1800)
				call disini
				call height(40)
				CALL HNAME(45)
				call hwfont
				call AXSLEN(2450,1400)
				call WINTIT("Click right mouse button to close")
				call ERRMOD("ALL","OFF")
				call AXSPOS(380,1550)
                !Set axis style
                CALL NAMDIS(40,'Y')
				CALL NAME('Radial distance (Angstrom)','X')
				CALL NAME('Electron density (a.u.)','Y')
				CALL TICKS(1,'XY') !1 tick between two labels
                CALL LABDIG(1,"X")
                if (isel2==3) then
                    call AXSSCL('log','Y')
                    Ymin=-5 !Start from 1E-5
                    Ymax=ceiling(log10(maxval(radrho)))
                    Ystep=1
                    call labels('log','Y')
				    CALL LABDIG(-1,"Y") !Do not show digit in Y
				    CALL GRAF(0D0,4D0,0D0,0.2D0, Ymin,Ymax,Ymin,Ystep) !Plot r=0~4 Angstrom
                else if (isel2==4) then
                    call AXSSCL('lin','Y')
                    Ymin=0
                    Ymax=min(max(maxval(radrho),maxval(fitrho)),2D0)
                    Ystep=(Ymax-Ymin)/10
                    call labels('float','Y')
				    CALL LABDIG(2,"Y")
				    CALL GRAF(0D0,2D0,0D0,0.2D0, Ymin,Ymax,Ymin,Ystep) !Plot r=0~2 Angstrom
                end if
                call SETRGB(0.8D0,0.8D0,0.8D0) !Shallow gray grid
			    call dash
			    call LINWID(1)
                CALL GRID(1,1)
                call solid
                !Draw legends and curves
                call legini(clegend,2,40)
				call legtit(' ') !Do now show legend title
				call frame(0) !No box around legend
				call linwid(5) !Use thick line
                call setcolor(5) !Black to plot actual density
                CALL LEGLIN(clegend,"Actual density",1)
				CALL CURVE(radr*b2a,radrho,npoint)
                call setcolor(3) !Blue to plot fitted density
                CALL LEGLIN(clegend,"Fitted density",2)
				CALL CURVE(radr*b2a,fitrho,npoint)
                call setcolor(5) !Black legend text
                call legend(clegend,7)
				call disfin
            else if (isel2==5) then
                open(10,file="fitdens.txt",status="replace")
                rtmp=0
                do while(.true.)
                    write(10,"(f8.4,f35.12)") rtmp*b2a,calcfitdens(rtmp,nparm,parm)
                    rtmp=rtmp+radstep/2
                    if (rtmp*b2a>10) exit
                end do
                close(10)
                write(*,*) "Done! fitdens.txt has been exported in current folder"
                write(*,*) "Column 1: Radial distance (Angstrom)"
                write(*,*) "Column 2: Fitted density (a.u.)"
            else if (isel2==6) then
                do ntmp=40,300,20
                    rhoint=fitdensint(ntmp,nparm,parm(1:nparm))
                    write(*,"(' Number of integration points:',i5,'    Integral:',f16.8)") ntmp,rhoint
                end do
            else if (isel2==7) then
                write(*,*) "Input radial distance in Angstrom, e.g. 3.8"
                read(*,*) rtmp
                write(*,"(' Fitted density is',1PE16.8,' a.u.')") calcfitdens(rtmp/b2a,nparm,parm)
            else if (isel2==8) then
                write(c80tmp,"(i3.3,'_',a,'.txt')") a(1)%index,trim(ind2name(a(1)%index))
                open(10,file=trim(c80tmp),status="replace")
                write(10,"(a,i3,a)") "case(",a(1)%index,")"
                if (ifunctype==1) write(10,"(a,i2)") "    nSTO=",nfitfunc
                if (ifunctype==2) write(10,"(a,i2)") "    nGTF=",nfitfunc
                do ifunc=1,nfitfunc
                    write(10,"('    atomcoeff(',i2,')=',1PD16.8)") ifunc,parm(ifunc)
                end do
                do ifunc=1,nfitfunc
                    write(10,"('    atomexp(',i2,')=',1PD16.8)") ifunc,parm(nfitfunc+ifunc)
                end do
                close(10)
                write(*,*) "Data has been outputted to "//trim(c80tmp)
            end if
        end do
        
        deallocate(radr,radrho,fiterr,fitrho)
        if (npoint_CB>0) deallocate(radr_CB,radw_CB,rho_CB)
    end if
end do

end subroutine


!!---- Input coefficients and exponents, return array containing difference between actual density and fitted density at positions in radr(:) array
!radr, radrho, ifunctype and ifittype in fitatmdens_mod are involved
!If iflag=-999, the returned "diff" will correspond to fitted density
!The arguments are required by lmdif1 routine in MINPACK
subroutine atmdens_fiterr(npoint,nparm,parm,diff,iflag)
use fitatmdens_mod
implicit real*8 (a-h,o-z)
integer npoint,nparm,iflag
real*8 :: parm(nparm),diff(npoint)
do ipt=1,npoint
    tmpval=0
    do ifunc=1,nfitfunc
        coeff=parm(ifunc)
        if (ifixexp==0) then
            expon=parm(nfitfunc+ifunc)
        else
            expon=exp_fit(ifunc)
        end if
        if (ifunctype==1) then !STO
            tmpval=tmpval+coeff*exp(-expon*radr(ipt))
        else if (ifunctype==2) then !GTF
            tmpval=tmpval+coeff*exp(-expon*radr(ipt)**2)
        end if
    end do
    if (iflag==-999) then
        diff(ipt)=tmpval
    else
        if (ifittype==1) then
            diff(ipt)=tmpval-radrho(ipt)
        else if (ifittype==2) then
            diff(ipt)=abs(tmpval-radrho(ipt))/radrho(ipt)
        else if (ifittype==3) then
            diff(ipt)=(tmpval-radrho(ipt))*radr(ipt)**2
        end if
    end if
end do
end subroutine

!!---- Input coefficients and exponents, return the array containing fitted density at positions in radr(:)
subroutine calcfitdens_arr(npoint,nparm,parm,fitrho)
integer npoint,nparm
real*8 parm(nparm),fitrho(npoint)
call atmdens_fiterr(npoint,nparm,parm,fitrho,-999)
end subroutine

!!---- Input coefficients and exponents, return value of fitted density at a given radial distance
real*8 function calcfitdens(r,nparm,parm)
use fitatmdens_mod
implicit real*8 (a-h,o-z)
real*8 parm(nparm),r
calcfitdens=0
do ifunc=1,nfitfunc
    if (ifunctype==1) then !STO
        calcfitdens=calcfitdens+parm(ifunc)*exp(-parm(nfitfunc+ifunc)*r)
    else if (ifunctype==2) then !GTF
        calcfitdens=calcfitdens+parm(ifunc)*exp(-parm(nfitfunc+ifunc)*r**2)
    end if
end do
end function

!!---- Return integral of fitted density based on input number of integration points and parameters
!ifunctype in fitatmdens_mod is involved
real*8 function fitdensint(nradpt,nparm,parm)
use defvar
use fitatmdens_mod
implicit real*8 (a-h,o-z)
integer nradpt,nparm
real*8 parm(nparm),radr_int(nradpt),radw_int(nradpt)
parmbk=1D0
do i=1,nradpt !Combine spherical point&weights with second kind Gauss-Chebyshev method for radial part
	radx=cos(i*pi/(nradpt+1))
	radr_int(i)=(1+radx)/(1-radx)*parmbk
	radw_int(i)=2*pi/(nradpt+1)*parmbk**3 *(1+radx)**2.5D0/(1-radx)**3.5D0 *4*pi
end do
fitdensint=0
do i=nradpt,1,-1 !From close to far
    rhotmp=0
    do ifunc=1,nfitfunc
        if (ifunctype==1) then !STO
            rhotmp=rhotmp+parm(ifunc)*exp(-parm(nfitfunc+ifunc)*radr_int(i))
        else if (ifunctype==2) then !GTF
            rhotmp=rhotmp+parm(ifunc)*exp(-parm(nfitfunc+ifunc)*radr_int(i)**2)
        end if
    end do
    fitdensint=fitdensint+rhotmp*radw_int(i)
end do
end function





!!----------- Simulating scanning tunneling microscope (STM) image
!Main ref: https://en.wikipedia.org/wiki/Scanning_tunneling_microscope
!Partial ref: Tersoff and Hamann, Theory of the scanning tunneling microscope, PRB, 31, 805 (1985)
subroutine STM
use defvar
use GUI
use functions
use util
implicit real*8 (a-h,o-z)
integer :: imode=2
real*8 :: bias=0
character c80tmp*80
real*8,external :: LDOS_STM

if (allocated(cubmat)) deallocate(cubmat)
nx=200;ny=200
!Set initial range, in Bohr
if (ifPBC==0) then
    orgx=minval(a%x)-3
    endx=maxval(a%x)+3
    orgy=minval(a%y)-3
    endy=maxval(a%y)+3
else
    call cellmaxxyz(endx,endy,zmax)
    call cellminxyz(orgx,orgy,zmin)
end if
orgz=maxval(a%z)+0.7D0/b2a !Scan Z=0.7~2.5 Angstrom with respect to top atom
endz=orgz+1.8D0/b2a

if (.not.allocated(b)) then
    write(*,"(a)") " Error: In order to use this function, the input file must at least contain GTF information! See Section 2.5 of manual for detail."
    write(*,*) "Press ENTER button to return"
    read(*,*)
    return
end if

if (wfntype==3.or.wfntype==4) then
    write(*,"(a)") " Error: This function does not formally support wavefunction with non-integer orbital occupancy!"
    write(*,"(a)") " Please enter subfunction 9 of main function 300 to determine Fermi level, which can be used in the present function, and &
    &at the same time, all orbital occupancies will be set to integer"
    write(*,*) "Press ENTER button to return"
    read(*,*)
    return
else if (wfntype==2) then
    write(*,"(a)") " Error: Restricted open-shell wavefunction is not directly supported by this function. You should first use subfunction 37 in &
    &main function 6 to transform the wavefunction to equivalent unrestricted open-shell form!"
    write(*,*) "Press ENTER button to return"
    read(*,*)
    return
else !Single-determinant wavefunction
    if (allocated(CObasa)) then
        call getHOMOidx
        Ef=(MOene(idxHOMO)+MOene(idxHOMO+1))/2
        bias=MOene(idxHOMO)-Ef
    
        if (wfntype==0) then
            write(*,*) "Note: The default Fermi level has been set to average of E(HOMO) and E(LUMO)"
        else
            write(*,*) "Note: The default Fermi level has been set to average of E(HOMO) and E(LUMO) of alpha spin. In this case, &
            &the result will be problematic if bias voltage is set to positive value (electron flows from tip to sample)"
        end if
        write(*,"(a)") " The default bias voltage has been set to the difference between E(HOMO) and Fermi level, &
        &therefore under default setting only HOMO will be imaged"
    else
        Ef=maxval(MOene)
        write(*,*) "Note: The default Fermi level has been set to HOMO"
        write(*,"(a)") " Note: Since there is no unoccupied MO, the bias voltage must be set to negative value (electron flows from sample to tip)"
    end if
end if

do while(.true.)
    write(*,*)
    write(*,*) " ----------- Simulating scanning tunneling microscope (STM) image -----------"
    write(*,*) "-1 Return"
    if (imode==1) write(*,*) "0 Calculating grid data of tunneling current!"
    if (imode==2) write(*,*) "0 Calculating tunneling current on the plane!"
    if (imode==1) write(*,*) "1 Toggle mode of STM image, current: Constant current"
    if (imode==2) write(*,*) "1 Toggle mode of STM image, current: Constant distance"
    write(*,"(a,f10.3,' V')") " 2 Set bias voltage, current:",bias*au2eV
    write(*,"(a,f10.3,' eV')") " 3 Set Fermi level, current:",Ef*au2eV
    !write(*,"(a,f6.3,' eV')") " 3 Set FWHM for Gaussian broadening, current:",STM_FWHM
    if (imode==1) write(*,"(a,3i5)") " 4 Set number of grid points in X,Y,Z, current:",nx,ny,nz
    if (imode==2) write(*,"(a,3i5)") " 4 Set number of grid points in X and Y, current:",nx,ny
    write(*,"(a,f8.3,a,f8.3,a)") " 5 Set range in X direction, current: From",orgx*b2a," to",endx*b2a," Angstrom"
    write(*,"(a,f8.3,a,f8.3,a)") " 6 Set range in Y direction, current: From",orgy*b2a," to",endy*b2a," Angstrom"
    if (imode==1) write(*,"(a,f8.3,a,f8.3,a)") " 7 Set range in Z direction, current: From",orgz*b2a," to",endz*b2a," Angstrom"
    if (imode==2) write(*,"(a,f8.3,a)") " 7 Set Z coordinate of the XY plane, current:",orgz*b2a," Angstrom"
    read(*,*) isel
    
    if (isel==-1) then
        return
    else if (isel==1) then
        if (imode==1) then
            imode=2
            nx=200;ny=200
        else if (imode==2) then
            imode=1
            nx=150;ny=150;nz=80
        end if
    else if (isel==2) then
        write(*,*) "Input bias voltage in V, e.g. -3.5"
        write(*,"(a)") " Note: Negative value lets electron flow from sample to tip, thus density of occupied MOs are imaged. &
        &Positive value lets electron flow from tip to sample, thus unoccupied MOs are imaged."
        read(*,*) bias
        bias=bias/au2eV
    else if (isel==3) then
        write(*,*) "Input Fermi energy in eV, e.g. -5.82"
        read(*,*) Ef
        Ef=Ef/au2eV
    else if (isel==4) then
        if (imode==1) then
            write(*,*) "1 Coarse grid (100*100*40)"
            write(*,*) "2 Medium grid (150*150*70)"
            write(*,*) "3 Fine grid (200*200*100)"
            write(*,*) "or, directly input number of grid points in X,Y,Z, e.g. 80,80,30"
            read(*,"(a)") c80tmp
            read(c80tmp,*,iostat=ierror) nx,ny,nz
            if (ierror/=0) then
                read(c80tmp,*) isel2
                if (isel2==1) then
                    nx=100;ny=100;nz=40
                else if (isel2==2) then
                    nx=150;ny=150;nz=70
                else if (isel2==3) then
                    nx=200;ny=200;nz=100
                end if
            end if
        else if (imode==2) then
            write(*,*) "Input number of grid points in X and Y, e.g. 80,80"
            read(*,*) nx,ny
        end if
    else if (isel==5) then
        write(*,*) "Input lower and upper limit of X in Angstrom, e.g. -5.8,6.4"
        write(*,"(a)") " If you only input a number, it will be employed as extension distance (in Angstrom) in X direction to properly determine the X range"
        read(*,"(a)") c80tmp
        read(c80tmp,*,iostat=ierror) orgx,endx
        if (ierror==0) then
            orgx=orgx/b2a
            endx=endx/b2a
        else
            read(c80tmp,*) ext
            orgx=minval(a%x)-ext/b2a
            endx=maxval(a%x)+ext/b2a
        end if
    else if (isel==6) then
        write(*,*) "Input lower and upper limit of Y in Angstrom, e.g. -5.8,6.4"
        write(*,"(a)") " If you only input a number, it will be employed as extension distance (in Angstrom) in Y direction to properly determine the X range"
        read(*,"(a)") c80tmp
        read(c80tmp,*,iostat=ierror) orgy,endy
        if (ierror==0) then
            orgy=orgy/b2a
            endy=endy/b2a
        else
            read(c80tmp,*) ext
            orgy=minval(a%y)-ext/b2a
            endy=maxval(a%y)+ext/b2a
        end if
    else if (isel==7) then
        if (imode==1) then
            write(*,*) "Input lower and upper limit of Z in Angstrom, e.g. 0,2.5"
            read(*,*) orgz,endz
            orgz=orgz/b2a
            endz=endz/b2a
        else if (imode==2) then
            write(*,*) "Input Z coordinate of the XY plane in Angstrom, e.g. 2.2"
            read(*,*) orgz
            orgz=orgz/b2a
        end if
    
    else if (isel==0) then !Start calculation !!!
        
        !Show which MOs will be taken into account
        if (bias<=0) then
            Elow=Ef+bias
            Ehigh=Ef
        else
            Elow=Ef
            Ehigh=Ef+bias
        end if
        write(*,"(/,' Lower limit of MO energy considered in the calculation:',f12.3,' eV')") Elow*au2eV
        write(*,"(' Upper limit of MO energy considered in the calculation:',f12.3,' eV')") Ehigh*au2eV
        write(*,*) "The MOs taken into account in the current STM simulation:"
        ialphabeg=0 !Record range of alpha (or spatial) MOs to be considered
        ialphaend=0
        ibetabeg=0 !Record range of beta MOs to be considered
        ibetaend=0
        nconsider=0
        do imo=1,nmo
            iadd=0
            if (bias<=0) then !Electron flows from sample to tip
                if (MOocc(imo)/=0.and.MOene(imo)>=Elow.and.MOene(imo)<=Ehigh) then
                    write(*,"(' MO',i6,'   Occ=',f6.3,'   Energy=',f12.4,' eV   Type: ',a)") imo,MOocc(imo),MOene(imo)*au2eV,trim(orbtypename(MOtype(imo)))
                    iadd=1
                end if
            else if (bias>0) then !Electron flows from tip to sample
                if (MOocc(imo)==0.and.MOene(imo)>=Elow.and.MOene(imo)<=Ehigh) then
                    write(*,"(' MO',i6,'   Occ=',f6.3,'   Energy=',f12.4,' eV   Type: ',a)") imo,MOocc(imo),MOene(imo)*au2eV,trim(orbtypename(MOtype(imo)))
                    iadd=1
                end if
            end if
            if (iadd==1) then
                if (MOtype(imo)<=1) then
                    if (ialphabeg==0) ialphabeg=imo
                    ialphaend=imo
                else
                    if (ibetabeg==0) ibetabeg=imo
                    ibetaend=imo
                end if
                nconsider=nconsider+1
            end if
        end do
        if (nconsider==0) then
            write(*,*) "None. Therefore the calculation is canceled"
            cycle
        else
            if (wfntype==0) then
                write(*,"(' Range of MOs to be taken into account:',2i8)") ialphabeg,ialphaend
            else
                write(*,"(' Range of alpha MOs to be taken into account:',2i8)") ialphabeg,ialphaend
                write(*,"(' Range of beta MOs to be taken into account: ',2i8)") ibetabeg,ibetaend
            end if
            write(*,"(' Totally',i5,' MOs are taken into account',/)") nconsider
        end if
        
        dx=(endx-orgx)/(nx-1)
        dy=(endy-orgy)/(ny-1)
        !Prepare settings for plane plot, they are utilized by "drawplane" routine via "planemap_interface" routine
        call gencontour(0,0D0,0D0,0) !Generate contour lines
        ngridnum1=nx
        ngridnum2=ny
        plesel=1 !XY plane
        disshowlabel=100 !Very broad threshold to make sure showing all atom labels
        ilenunit2D=2 !Use Angstrom
        planestpx=(endx-orgx)*b2a/7
        planestpy=(endy-orgy)*b2a/7
        iclrtrans=6 !Grey transition in color-filled map
        iatom_on_plane=1 !Show atom label on map
        numdigz=4
        
        if (imode==1) then !Constant current STM
            dz=(endz-orgz)/(nz-1)
            gridv1=(/ dx,0D0,0D0 /)
            gridv2=(/ 0D0,dy,0D0 /)
            gridv3=(/ 0D0,0D0,dz /)
	        write(*,"(' Grid spacings in X,Y,Z are',3f12.6,' Bohr')") dx,dy,dz
            if (ifPBC==0) then
	            call gen_GTFuniq(0) !Generate unique GTFs, for faster evaluation in orbderv
            else
	            call gen_neigh_GTF !Generate neighbouring GTFs list at reduced grids, for faster evaluation
            end if
            write(*,*) "Calculating, please wait..."
            allocate(cubmat(nx,ny,nz))
            call walltime(iwalltime1)
            ifinish=0;ishowprog=1
            ntmp=floor(ny*nz/100D0)
            !$OMP PARALLEL DO SHARED(cubmat,ifinish) PRIVATE(ix,xpos,iy,ypos,iz,zpos) schedule(dynamic) NUM_THREADS(nthreads) collapse(2)
            do iz=1,nz
                do iy=1,ny
                    do ix=1,nx
                        call getgridxyz(ix,iy,iz,xpos,ypos,zpos)
                        cubmat(ix,iy,iz)=LDOS_STM(xpos,ypos,zpos,ialphabeg,ialphaend)
                        if (wfntype==0) then
                            cubmat(ix,iy,iz)=cubmat(ix,iy,iz)*2
                        else if (wfntype==1.and.ibetaend/=0) then !Beta part
                            cubmat(ix,iy,iz)=cubmat(ix,iy,iz)+LDOS_STM(xpos,ypos,zpos,ibetabeg,ibetaend)
                        end if
                    end do
		            if (ntmp/=0) then
		                !$OMP CRITICAL
		                ifinish=ifinish+1
		                ishowprog=mod(ifinish,ntmp)
		                if (ishowprog==0) call showprog(floor(100D0*ifinish/(ny*nz)),100)
        	            !$OMP END CRITICAL
                    end if
                end do
            end do
            !$OMP END PARALLEL DO
            if (ishowprog/=0) call showprog(100,100)
            call walltime(iwalltime2)
            write(*,"(' Calculation took up time',i10,' s')") iwalltime2-iwalltime1
            valmax=maxval(cubmat)
            write(*,"(' Maximal value (LDOS) is',f12.6,' a.u.')") valmax
            sur_value=valmax/2 !For isosurface plot
            
            do while(.true.)
                write(*,*)
                write(*,*) "          ------------------- Post-processing menu -------------------"
                write(*,*) "0 Return"
                write(*,*) "1 Visualize isosurface of current"
                write(*,*) "2 Export grid data of current as STM.cub in current folder"
                write(*,*) "3 Calculate and visualize constant current STM image"
                read(*,*) isel2
                if (isel2==0) then
                    deallocate(cubmat)
                    exit
                else if (isel2==1) then
                    call drawisosurgui(1)
                else if (isel2==2) then
                    open(10,file="STM.cub",status="replace")
			        call outcube(cubmat,nx,ny,nz,orgx,orgy,orgz,gridv1,gridv2,gridv3,10)
                    close(10)
                    write(*,*) "Exporting finished!"
                else if (isel2==3) then
                    write(*,*) "Input constant current value, e.g. 0.004"
                    write(*,"(' Note: The value should be larger than 0 and smaller than',f10.6)") valmax
                    read(*,*) constcurr
                    write(*,*) "Calculating constant current map, please wait..."
                    allocate(planemat(nx,ny))
                    ifinish=0
                    do iy=1,ny
                        do ix=1,nx
                            !Gradually decrease tip from high z to low z, until isosurface is encountered, and using linear interpolation to determine its position
                            do iz=nz,2,-1
                                call getgridxyz(ix,iy,iz,xpos,ypos,zpos)
                                zposnext=orgz+(iz-2)*dz
                                val=cubmat(ix,iy,iz)
                                valnext=cubmat(ix,iy,iz-1)
                                if (val<constcurr.and.valnext>constcurr) then
                                    zdiffmin=zposnext+(constcurr-valnext)/(val-valnext)*dz
                                    exit
                                end if
                            end do
                            if (iz==1) zdiffmin=orgz !Failed to determine isosurface position
                            planemat(ix,iy)=zdiffmin*b2a
                        end do
                    end do
                    
                    write(*,"(' Minimal Z is',f12.6,' Angstrom')") minval(planemat)
                    write(*,"(' Maximal Z is',f12.6,' Angstrom')") maxval(planemat)
                    clrlow=minval(planemat)*0.99999D0;clrhigh=maxval(planemat)*1.00001D0 !Avoid a few points marginally exceed upper limit
                    planestpz=(clrhigh-clrlow)/10
                    orgz2D=endz !In fact this is meaningless for present case, but can be used to determine distance for plotting atomic labels, namely distance between atom and maximum z of calculated region
                    idrawtype=1
                    idrawcontour=0
                    call gencontour(2,clrlow,clrhigh,10) !Generate contour lines evenly covering lower and upper limits
                    call planemap_interface("constant current STM","STM",orgx,endx,orgy,endy,clrlow,clrhigh)
                    deallocate(planemat)
                end if
            end do
        
        else if (imode==2) then !Constant height STM
	        write(*,"(' Grid spacings in X and Y are',2f12.6,' Bohr')") dx,dy
            write(*,*) "Calculating, please wait..."
            allocate(planemat(nx,ny))
            !$OMP PARALLEL DO SHARED(planemat) PRIVATE(ix,xpos,iy,ypos) schedule(dynamic) NUM_THREADS(nthreads)
            do iy=1,ny
                do ix=1,nx
                    xpos=orgx+(ix-1)*dx
                    ypos=orgy+(iy-1)*dy
                    planemat(ix,iy)=LDOS_STM(xpos,ypos,orgz,ialphabeg,ialphaend)
                    if (wfntype==0) then
                        planemat(ix,iy)=planemat(ix,iy)*2
                    else if (wfntype==1.and.ibetaend/=0) then !Beta part
                        planemat(ix,iy)=planemat(ix,iy)+LDOS_STM(xpos,ypos,orgz,ibetabeg,ibetaend)
                    end if
                end do
            end do
            !$OMP END PARALLEL DO
            write(*,"(' Maximal value (LDOS) is',f12.6,' a.u.')") maxval(planemat)
            clrlow=0D0
            clrhigh=maxval(planemat)
            planestpz=(clrhigh-clrlow)/10
            orgz2D=orgz
            idrawtype=1
            idrawcontour=0
            call planemap_interface("constant height STM","STM",orgx,endx,orgy,endy,clrlow,clrhigh)
            deallocate(planemat)
        end if
        
    end if
end do

end subroutine


!!-------- Return LDOS at x,y,z (Bohr) contributed by MO from ibeg to iend. Invoked by subroutine STM
real*8 function LDOS_STM(x,y,z,ibeg,iend)
use defvar
use functions
implicit real*8 (a-h,o-z)
real*8 x,y,z,wfnval(nmo)
integer ibeg,iend

call orbderv(1,ibeg,iend,x,y,z,wfnval)
LDOS_STM=0
do imo=ibeg,iend
    LDOS_STM=LDOS_STM+wfnval(imo)**2
end do
end function




!!--------- Calculate electric dipole/multipole moments and electronic spatial extent based on analytic integrals
subroutine calc_multipole
use defvar
use util
implicit real*8 (a-h,o-z)

!Calculate based on atomic charges, and print dipole moment information
if (ifiletype==4) then
    write(*,"(a)") " Note: Wavefunction information is not available, the data will be evaluated based on atomic charges"
    xdip=0
    ydip=0
    zdip=0
    do iatm=1,ncenter
        xdip=xdip+a(iatm)%x*a(iatm)%charge
        ydip=ydip+a(iatm)%y*a(iatm)%charge
        zdip=zdip+a(iatm)%z*a(iatm)%charge
    end do
    write(*,"(/,' Dipole moment (a.u.): ',3f14.6)") xdip,ydip,zdip
    write(*,"(' Dipole moment (Debye):',3f14.6)") xdip*au2debye,ydip*au2debye,zdip*au2debye
    dipmag=dsqrt(xdip**2+ydip**2+zdip**2)
    write(*,"(' Magnitude of dipole moment:',f14.6,' a.u.',f14.6,' Debye')") dipmag,dipmag*au2debye
    
    xxinttot=0;yyinttot=0;zzinttot=0;xyinttot=0;yzinttot=0;xzinttot=0
    xxxinttot=0;yyyinttot=0;zzzinttot=0;yzzinttot=0
    xzzinttot=0;xxzinttot=0;yyzinttot=0;xxyinttot=0;xyyinttot=0;xyzinttot=0
    xxxxinttot=0;yyyyinttot=0;zzzzinttot=0;xxxyinttot=0;xxxzinttot=0
    yyyxinttot=0;yyyzinttot=0;zzzxinttot=0;zzzyinttot=0;xxyyinttot=0
    xxzzinttot=0;yyzzinttot=0;xxyzinttot=0;yyxzinttot=0;zzxyinttot=0
    do iatm=1,ncenter
        xxinttot=xxinttot+a(iatm)%x*a(iatm)%x*a(iatm)%charge
        yyinttot=yyinttot+a(iatm)%y*a(iatm)%y*a(iatm)%charge
        zzinttot=zzinttot+a(iatm)%z*a(iatm)%z*a(iatm)%charge
        xyinttot=xyinttot+a(iatm)%x*a(iatm)%y*a(iatm)%charge
        yzinttot=yzinttot+a(iatm)%y*a(iatm)%z*a(iatm)%charge
        xzinttot=xzinttot+a(iatm)%x*a(iatm)%z*a(iatm)%charge
	    xxxinttot=xxxinttot+a(iatm)%x*a(iatm)%x*a(iatm)%x*a(iatm)%charge
	    yyyinttot=yyyinttot+a(iatm)%y*a(iatm)%y*a(iatm)%y*a(iatm)%charge
	    zzzinttot=zzzinttot+a(iatm)%z*a(iatm)%z*a(iatm)%z*a(iatm)%charge
	    yzzinttot=yzzinttot+a(iatm)%y*a(iatm)%z*a(iatm)%z*a(iatm)%charge
	    xzzinttot=xzzinttot+a(iatm)%x*a(iatm)%z*a(iatm)%z*a(iatm)%charge
	    xxzinttot=xxzinttot+a(iatm)%x*a(iatm)%x*a(iatm)%z*a(iatm)%charge
	    yyzinttot=yyzinttot+a(iatm)%y*a(iatm)%y*a(iatm)%z*a(iatm)%charge
	    xxyinttot=xxyinttot+a(iatm)%x*a(iatm)%x*a(iatm)%y*a(iatm)%charge
	    xyyinttot=xyyinttot+a(iatm)%x*a(iatm)%y*a(iatm)%y*a(iatm)%charge
	    xyzinttot=xyzinttot+a(iatm)%x*a(iatm)%y*a(iatm)%z*a(iatm)%charge
        xxxxinttot=xxxxinttot+a(iatm)%x*a(iatm)%x*a(iatm)%x*a(iatm)%x*a(iatm)%charge
        yyyyinttot=yyyyinttot+a(iatm)%y*a(iatm)%y*a(iatm)%y*a(iatm)%y*a(iatm)%charge
        zzzzinttot=zzzzinttot+a(iatm)%z*a(iatm)%z*a(iatm)%z*a(iatm)%z*a(iatm)%charge
        xxxyinttot=xxxyinttot+a(iatm)%x*a(iatm)%x*a(iatm)%x*a(iatm)%y*a(iatm)%charge
        xxxzinttot=xxxzinttot+a(iatm)%x*a(iatm)%x*a(iatm)%x*a(iatm)%z*a(iatm)%charge
        yyyxinttot=yyyxinttot+a(iatm)%y*a(iatm)%y*a(iatm)%y*a(iatm)%x*a(iatm)%charge
        yyyzinttot=yyyzinttot+a(iatm)%y*a(iatm)%y*a(iatm)%y*a(iatm)%z*a(iatm)%charge
        zzzxinttot=zzzxinttot+a(iatm)%z*a(iatm)%z*a(iatm)%z*a(iatm)%x*a(iatm)%charge
        zzzyinttot=zzzyinttot+a(iatm)%z*a(iatm)%z*a(iatm)%z*a(iatm)%y*a(iatm)%charge
        xxyyinttot=xxyyinttot+a(iatm)%x*a(iatm)%x*a(iatm)%y*a(iatm)%y*a(iatm)%charge
        xxzzinttot=xxzzinttot+a(iatm)%x*a(iatm)%x*a(iatm)%z*a(iatm)%z*a(iatm)%charge
        yyzzinttot=yyzzinttot+a(iatm)%y*a(iatm)%y*a(iatm)%z*a(iatm)%z*a(iatm)%charge
        xxyzinttot=xxyzinttot+a(iatm)%x*a(iatm)%x*a(iatm)%y*a(iatm)%z*a(iatm)%charge
        yyxzinttot=yyxzinttot+a(iatm)%y*a(iatm)%y*a(iatm)%x*a(iatm)%z*a(iatm)%charge
        zzxyinttot=zzxyinttot+a(iatm)%z*a(iatm)%z*a(iatm)%x*a(iatm)%y*a(iatm)%charge
    end do

else !Calculation based on wavefunction information, and print dipole moment information
    if (ispecial==1) then
        xnucdip=0
        ynucdip=0
        znucdip=0
        do iatm=1,ncenter
            xnucdip=xnucdip+a(iatm)%x*a(iatm)%charge
            ynucdip=ynucdip+a(iatm)%y*a(iatm)%charge
            znucdip=znucdip+a(iatm)%z*a(iatm)%charge
        end do
        write(*,"(/,' Dipole moment from nuclear charges (a.u.): ',3f11.6)") xnucdip,ynucdip,znucdip
        write(*,"(a)") " Because ispecial=1, now displacing nuclear coordinates to make their contributions to dipole moment vanishing"
        sumnuc=sum(a%charge)
        do iatm=1,ncenter
            a(iatm)%x=a(iatm)%x-xnucdip/sumnuc
            a(iatm)%y=a(iatm)%y-ynucdip/sumnuc
            a(iatm)%z=a(iatm)%z-znucdip/sumnuc
        end do
        write(*,*) "Done!"
    end if

    if (allocated(CObasa)) then
        write(*,"(a)") " Calculating electric dipole, quadruple, octopole and Hexadecapole moment integral matrix..."
        call genMultipolebas_curr

        xinttot=sum(Dbas(1,:,:)*Ptot(:,:))
        yinttot=sum(Dbas(2,:,:)*Ptot(:,:))
        zinttot=sum(Dbas(3,:,:)*Ptot(:,:))

        xxinttot=sum(Quadbas(1,:,:)*Ptot(:,:))
        yyinttot=sum(Quadbas(2,:,:)*Ptot(:,:))
        zzinttot=sum(Quadbas(3,:,:)*Ptot(:,:))
        xyinttot=sum(Quadbas(4,:,:)*Ptot(:,:))
        yzinttot=sum(Quadbas(5,:,:)*Ptot(:,:))
        xzinttot=sum(Quadbas(6,:,:)*Ptot(:,:))

        xxxinttot=sum(Octobas(1,:,:)*Ptot(:,:))
        yyyinttot=sum(Octobas(2,:,:)*Ptot(:,:))
        zzzinttot=sum(Octobas(3,:,:)*Ptot(:,:))
        yzzinttot=sum(Octobas(4,:,:)*Ptot(:,:))
        xzzinttot=sum(Octobas(5,:,:)*Ptot(:,:))
        xxzinttot=sum(Octobas(6,:,:)*Ptot(:,:))
        yyzinttot=sum(Octobas(7,:,:)*Ptot(:,:))
        xxyinttot=sum(Octobas(8,:,:)*Ptot(:,:))
        xyyinttot=sum(Octobas(9,:,:)*Ptot(:,:))
        xyzinttot=sum(Octobas(10,:,:)*Ptot(:,:))
    
        xxxxinttot=sum(Hexdebas(1,:,:)*Ptot(:,:))
        yyyyinttot=sum(Hexdebas(2,:,:)*Ptot(:,:))
        zzzzinttot=sum(Hexdebas(3,:,:)*Ptot(:,:))
        xxxyinttot=sum(Hexdebas(4,:,:)*Ptot(:,:))
        xxxzinttot=sum(Hexdebas(5,:,:)*Ptot(:,:))
        yyyxinttot=sum(Hexdebas(6,:,:)*Ptot(:,:))
        yyyzinttot=sum(Hexdebas(7,:,:)*Ptot(:,:))
        zzzxinttot=sum(Hexdebas(8,:,:)*Ptot(:,:))
        zzzyinttot=sum(Hexdebas(9,:,:)*Ptot(:,:))
        xxyyinttot=sum(Hexdebas(10,:,:)*Ptot(:,:))
        xxzzinttot=sum(Hexdebas(11,:,:)*Ptot(:,:))
        yyzzinttot=sum(Hexdebas(12,:,:)*Ptot(:,:))
        xxyzinttot=sum(Hexdebas(13,:,:)*Ptot(:,:))
        yyxzinttot=sum(Hexdebas(14,:,:)*Ptot(:,:))
        zzxyinttot=sum(Hexdebas(15,:,:)*Ptot(:,:))
    
    else if (allocated(b)) then
        write(*,*) "Calculating density matrix based on GTFs..."
        call genPprim
        write(*,"(a)") " Calculating electric dipole, quadruple, octopole and Hexadecapole moment integral matrix..."
        call genMultipoleprim

        xinttot=sum(Dprim(1,:,:)*Ptot_prim(:,:))
        yinttot=sum(Dprim(2,:,:)*Ptot_prim(:,:))
        zinttot=sum(Dprim(3,:,:)*Ptot_prim(:,:))

        xxinttot=sum(Quadprim(1,:,:)*Ptot_prim(:,:))
        yyinttot=sum(Quadprim(2,:,:)*Ptot_prim(:,:))
        zzinttot=sum(Quadprim(3,:,:)*Ptot_prim(:,:))
        xyinttot=sum(Quadprim(4,:,:)*Ptot_prim(:,:))
        yzinttot=sum(Quadprim(5,:,:)*Ptot_prim(:,:))
        xzinttot=sum(Quadprim(6,:,:)*Ptot_prim(:,:))

        xxxinttot=sum(Octoprim(1,:,:)*Ptot_prim(:,:))
        yyyinttot=sum(Octoprim(2,:,:)*Ptot_prim(:,:))
        zzzinttot=sum(Octoprim(3,:,:)*Ptot_prim(:,:))
        yzzinttot=sum(Octoprim(4,:,:)*Ptot_prim(:,:))
        xzzinttot=sum(Octoprim(5,:,:)*Ptot_prim(:,:))
        xxzinttot=sum(Octoprim(6,:,:)*Ptot_prim(:,:))
        yyzinttot=sum(Octoprim(7,:,:)*Ptot_prim(:,:))
        xxyinttot=sum(Octoprim(8,:,:)*Ptot_prim(:,:))
        xyyinttot=sum(Octoprim(9,:,:)*Ptot_prim(:,:))
        xyzinttot=sum(Octoprim(10,:,:)*Ptot_prim(:,:))

        xxxxinttot=sum(Hexdeprim(1,:,:)*Ptot_prim(:,:))
        yyyyinttot=sum(Hexdeprim(2,:,:)*Ptot_prim(:,:))
        zzzzinttot=sum(Hexdeprim(3,:,:)*Ptot_prim(:,:))
        xxxyinttot=sum(Hexdeprim(4,:,:)*Ptot_prim(:,:))
        xxxzinttot=sum(Hexdeprim(5,:,:)*Ptot_prim(:,:))
        yyyxinttot=sum(Hexdeprim(6,:,:)*Ptot_prim(:,:))
        yyyzinttot=sum(Hexdeprim(7,:,:)*Ptot_prim(:,:))
        zzzxinttot=sum(Hexdeprim(8,:,:)*Ptot_prim(:,:))
        zzzyinttot=sum(Hexdeprim(9,:,:)*Ptot_prim(:,:))
        xxyyinttot=sum(Hexdeprim(10,:,:)*Ptot_prim(:,:))
        xxzzinttot=sum(Hexdeprim(11,:,:)*Ptot_prim(:,:))
        yyzzinttot=sum(Hexdeprim(12,:,:)*Ptot_prim(:,:))
        xxyzinttot=sum(Hexdeprim(13,:,:)*Ptot_prim(:,:))
        yyxzinttot=sum(Hexdeprim(14,:,:)*Ptot_prim(:,:))
        zzxyinttot=sum(Hexdeprim(15,:,:)*Ptot_prim(:,:))
    else
        write(*,*) "Error: The current input file contain neither wavefunction information nor atomic charges, this function cannot be used!"
        write(*,*) "Press ENTER button to return"
        read(*,*)
        return
    end if

    ESEx=-xxinttot
    ESEy=-yyinttot
    ESEz=-zzinttot

    !Combine nuclear contribution and electron contribution to obtain multiple moments
    xnucdip=0
    ynucdip=0
    znucdip=0
    do iatm=1,ncenter
        xnucdip=xnucdip+a(iatm)%x*a(iatm)%charge
        ynucdip=ynucdip+a(iatm)%y*a(iatm)%charge
        znucdip=znucdip+a(iatm)%z*a(iatm)%charge
        xxinttot=xxinttot+a(iatm)%x*a(iatm)%x*a(iatm)%charge
        yyinttot=yyinttot+a(iatm)%y*a(iatm)%y*a(iatm)%charge
        zzinttot=zzinttot+a(iatm)%z*a(iatm)%z*a(iatm)%charge
        xyinttot=xyinttot+a(iatm)%x*a(iatm)%y*a(iatm)%charge
        yzinttot=yzinttot+a(iatm)%y*a(iatm)%z*a(iatm)%charge
        xzinttot=xzinttot+a(iatm)%x*a(iatm)%z*a(iatm)%charge
	    xxxinttot=xxxinttot+a(iatm)%x*a(iatm)%x*a(iatm)%x*a(iatm)%charge
	    yyyinttot=yyyinttot+a(iatm)%y*a(iatm)%y*a(iatm)%y*a(iatm)%charge
	    zzzinttot=zzzinttot+a(iatm)%z*a(iatm)%z*a(iatm)%z*a(iatm)%charge
	    yzzinttot=yzzinttot+a(iatm)%y*a(iatm)%z*a(iatm)%z*a(iatm)%charge
	    xzzinttot=xzzinttot+a(iatm)%x*a(iatm)%z*a(iatm)%z*a(iatm)%charge
	    xxzinttot=xxzinttot+a(iatm)%x*a(iatm)%x*a(iatm)%z*a(iatm)%charge
	    yyzinttot=yyzinttot+a(iatm)%y*a(iatm)%y*a(iatm)%z*a(iatm)%charge
	    xxyinttot=xxyinttot+a(iatm)%x*a(iatm)%x*a(iatm)%y*a(iatm)%charge
	    xyyinttot=xyyinttot+a(iatm)%x*a(iatm)%y*a(iatm)%y*a(iatm)%charge
	    xyzinttot=xyzinttot+a(iatm)%x*a(iatm)%y*a(iatm)%z*a(iatm)%charge
        xxxxinttot=xxxxinttot+a(iatm)%x*a(iatm)%x*a(iatm)%x*a(iatm)%x*a(iatm)%charge
        yyyyinttot=yyyyinttot+a(iatm)%y*a(iatm)%y*a(iatm)%y*a(iatm)%y*a(iatm)%charge
        zzzzinttot=zzzzinttot+a(iatm)%z*a(iatm)%z*a(iatm)%z*a(iatm)%z*a(iatm)%charge
        xxxyinttot=xxxyinttot+a(iatm)%x*a(iatm)%x*a(iatm)%x*a(iatm)%y*a(iatm)%charge
        xxxzinttot=xxxzinttot+a(iatm)%x*a(iatm)%x*a(iatm)%x*a(iatm)%z*a(iatm)%charge
        yyyxinttot=yyyxinttot+a(iatm)%y*a(iatm)%y*a(iatm)%y*a(iatm)%x*a(iatm)%charge
        yyyzinttot=yyyzinttot+a(iatm)%y*a(iatm)%y*a(iatm)%y*a(iatm)%z*a(iatm)%charge
        zzzxinttot=zzzxinttot+a(iatm)%z*a(iatm)%z*a(iatm)%z*a(iatm)%x*a(iatm)%charge
        zzzyinttot=zzzyinttot+a(iatm)%z*a(iatm)%z*a(iatm)%z*a(iatm)%y*a(iatm)%charge
        xxyyinttot=xxyyinttot+a(iatm)%x*a(iatm)%x*a(iatm)%y*a(iatm)%y*a(iatm)%charge
        xxzzinttot=xxzzinttot+a(iatm)%x*a(iatm)%x*a(iatm)%z*a(iatm)%z*a(iatm)%charge
        yyzzinttot=yyzzinttot+a(iatm)%y*a(iatm)%y*a(iatm)%z*a(iatm)%z*a(iatm)%charge
        xxyzinttot=xxyzinttot+a(iatm)%x*a(iatm)%x*a(iatm)%y*a(iatm)%z*a(iatm)%charge
        yyxzinttot=yyxzinttot+a(iatm)%y*a(iatm)%y*a(iatm)%x*a(iatm)%z*a(iatm)%charge
        zzxyinttot=zzxyinttot+a(iatm)%z*a(iatm)%z*a(iatm)%x*a(iatm)%y*a(iatm)%charge
    end do

    write(*,"(/,' X, Y, Z of center of positive charges (nuclear charges) in Angstrom',/,3f12.6)") &
    xnucdip/sum(a%charge)*b2a,ynucdip/sum(a%charge)*b2a,znucdip/sum(a%charge)*b2a
    write(*,"(' X, Y, Z of center of negative charges (electronic charges) in Angstrom',/,3f12.6)") &
    -xinttot/nelec*b2a,-yinttot/nelec*b2a,-zinttot/nelec*b2a

    write(*,"(/,' Dipole moment from nuclear charges (a.u.): ',3f11.6)") xnucdip,ynucdip,znucdip
    write(*,"(' Dipole moment from electrons (a.u.):       ',3f11.6)") xinttot,yinttot,zinttot
    xinttot=xinttot+xnucdip
    yinttot=yinttot+ynucdip
    zinttot=zinttot+znucdip
    write(*,*)
    write(*,"(' Dipole moment (a.u.): ',3f14.6)") xinttot,yinttot,zinttot
    write(*,"(' Dipole moment (Debye):',3f14.6)") xinttot*au2debye,yinttot*au2debye,zinttot*au2debye
    dipmag=sqrt(xinttot**2+yinttot**2+zinttot**2)
    write(*,"(' Magnitude of dipole moment:',f14.6,' a.u.',f14.6,' Debye')") dipmag,dipmag*au2debye
end if

!Print multipole moments
rrinttot=xxinttot+yyinttot+zzinttot
rrxinttot=xxxinttot+xyyinttot+xzzinttot
rryinttot=xxyinttot+yyyinttot+yzzinttot
rrzinttot=xxzinttot+yyzinttot+zzzinttot
write(*,*)
write(*,*) "Note: All units given below are in a.u."
write(*,"(/,' Quadrupole moments (Standard Cartesian form):')")
fac=1
!fac=au2debye*b2a !If using this factor, result will be identical to "Quadrupole moment (field-independent basis, Debye-Ang):" printed by Gaussian
write(*,"(' XX=',f12.6,'  XY=',f12.6,'  XZ=',f12.6)") xxinttot*fac,xyinttot*fac,xzinttot*fac
write(*,"(' YX=',f12.6,'  YY=',f12.6,'  YZ=',f12.6)") xyinttot*fac,yyinttot*fac,yzinttot*fac
write(*,"(' ZX=',f12.6,'  ZY=',f12.6,'  ZZ=',f12.6)") xzinttot*fac,yzinttot*fac,zzinttot*fac
write(*,"(' Quadrupole moments (Traceless Cartesian form):')")
!If removing the comment, the data will be identical to "Traceless Quadrupole moment (field-independent basis, Debye-Ang)" printed by Gaussian
QXX=(3*xxinttot-rrinttot)/2 !*au2debye*b2a/1.5D0
QYY=(3*yyinttot-rrinttot)/2 !*au2debye*b2a/1.5D0
QZZ=(3*zzinttot-rrinttot)/2 !*au2debye*b2a/1.5D0
QXY=3*xyinttot/2            !*au2debye*b2a/1.5D0
QXZ=3*xzinttot/2            !*au2debye*b2a/1.5D0
QYZ=3*yzinttot/2            !*au2debye*b2a/1.5D0
write(*,"(' XX=',f12.6,'  XY=',f12.6,'  XZ=',f12.6)") QXX,QXY,QXZ
write(*,"(' YX=',f12.6,'  YY=',f12.6,'  YZ=',f12.6)") QXY,QYY,QYZ
write(*,"(' ZX=',f12.6,'  ZY=',f12.6,'  ZZ=',f12.6)") QXZ,QYZ,QZZ
write(*,"(' Magnitude of the traceless quadrupole moment tensor:',f12.6)") sqrt(2D0/3D0*(QXX**2+QYY**2+QZZ**2))
R20=(3*zzinttot-rrinttot)/2D0 !Notice that the negative sign, because electrons carry negative charge
R2n1=dsqrt(3D0)*yzinttot
R2p1=dsqrt(3D0)*xzinttot
R2n2=dsqrt(3D0)*xyinttot
R2p2=dsqrt(3D0)/2D0*(xxinttot-yyinttot)
write(*,"(' Quadrupole moments (Spherical harmonic form):')")
write(*,"(' Q_2,0 =',f11.6,'   Q_2,-1=',f11.6,'   Q_2,1=',f11.6)") R20,R2n1,R2p1
write(*,"(' Q_2,-2=',f11.6,'   Q_2,2 =',f11.6)") R2n2,R2p2
write(*,"( ' Magnitude: |Q_2|=',f12.6)") dsqrt(R20**2+R2n1**2+R2p1**2+R2n2**2+R2p2**2)

R30=(5*zzzinttot-3*rrzinttot)/2D0
R3n1=dsqrt(3D0/8D0)*(5*yzzinttot-rryinttot)
R3p1=dsqrt(3D0/8D0)*(5*xzzinttot-rrxinttot)
R3n2=dsqrt(15D0)*xyzinttot
R3p2=dsqrt(15D0)*(xxzinttot-yyzinttot)/2D0
R3n3=dsqrt(5D0/8D0)*(3*xxyinttot-yyyinttot)
R3p3=dsqrt(5D0/8D0)*(xxxinttot-3*xyyinttot)
write(*,"(/,' Octopole moments (Cartesian form):')")
fac=1
!fac=au2debye*b2a*b2a !If using this factor, result will be identical to "Octapole moment (field-independent basis, Debye-Ang**2):" printed by Gaussian
write(*,"(' XXX=',f10.4,'  YYY=',f10.4,'  ZZZ=',f10.4,'  XYY=',f10.4,'  XXY=',f10.4)") &
xxxinttot*fac,yyyinttot*fac,zzzinttot*fac,xyyinttot*fac,xxyinttot*fac
write(*,"(' XXZ=',f10.4,'  XZZ=',f10.4,'  YZZ=',f10.4,'  YYZ=',f10.4,'  XYZ=',f10.4)") &
xxzinttot*fac,xzzinttot*fac,yzzinttot*fac,yyzinttot*fac,xyzinttot*fac
write(*,"(' Octopole moments (Spherical harmonic form):')")
write(*,"(' Q_3,0 =',f11.4,'  Q_3,-1=',f11.4,'  Q_3,1 =',f11.4)") R30,R3n1,R3p1
write(*,"(' Q_3,-2=',f11.4,'  Q_3,2 =',f11.4,'  Q_3,-3=',f11.4,'  Q_3,3 =',f11.4)") R3n2,R3p2,R3n3,R3p3
write(*,"( ' Magnitude: |Q_3|=',f12.4)") dsqrt(R30**2+R3n1**2+R3p1**2+R3n2**2+R3p2**2+R3n3**2+R3p3**2)

!The outputting order is identical to Gaussian
fac=1
!fac=au2debye*b2a*b2a*b2a !If using this, result will be identical to "Hexadecapole moment (field-independent basis, Debye-Ang**3):" printed by Gaussian
write(*,"(/,' Hexadecapole moments (Cartesian form):')")
write(*,"(' XXXX=',f16.4,'  YYYY=',f16.4,'  ZZZZ=',f16.4)") xxxxinttot*fac,yyyyinttot*fac,zzzzinttot*fac
write(*,"(' XXXY=',f16.4,'  XXXZ=',f16.4,'  YYYX=',f16.4)") xxxyinttot*fac,xxxzinttot*fac,yyyxinttot*fac
write(*,"(' YYYZ=',f16.4,'  ZZZX=',f16.4,'  ZZZY=',f16.4)") yyyzinttot*fac,zzzxinttot*fac,zzzyinttot*fac
write(*,"(' XXYY=',f16.4,'  XXZZ=',f16.4,'  YYZZ=',f16.4)") xxyyinttot*fac,xxzzinttot*fac,yyzzinttot*fac
write(*,"(' XXYZ=',f16.4,'  YYXZ=',f16.4,'  ZZXY=',f16.4)") xxyzinttot*fac,yyxzinttot*fac,zzxyinttot*fac
R40=(8*zzzzinttot+3*xxxxinttot+3*yyyyinttot+6*xxyyinttot-24*xxzzinttot-24*yyzzinttot)/8D0
R4n1=dsqrt(5D0/8D0)*(4*zzzyinttot-3*xxyzinttot-3*yyyzinttot)
R4p1=dsqrt(5D0/8D0)*(4*zzzxinttot-3*xxxzinttot-3*yyxzinttot)
R4n2=dsqrt(5D0)/2D0*(6*zzxyinttot-xxxyinttot-yyyxinttot)
R4p2=dsqrt(5D0)/4D0*(6*xxzzinttot-6*yyzzinttot-xxxxinttot+yyyyinttot)
R4n3=dsqrt(35D0/8D0)*(3*xxyzinttot-yyyzinttot)
R4p3=dsqrt(35D0/8D0)*(xxxzinttot-3*yyxzinttot)
R4n4=dsqrt(35D0)/2D0*(xxxyinttot-yyyxinttot)
R4p4=dsqrt(35D0)/8D0*(xxxxinttot-6*xxyyinttot+yyyyinttot)
write(*,"(' Hexadecapole moments (Spherical harmonic form):')")
write(*,"(' Q_4,0 =',f14.4,'  Q_4,-1=',f14.4,'  Q_4,1 =',f14.4)") R40,R4n1,R4p1
write(*,"(' Q_4,-2=',f14.4,'  Q_4,2 =',f14.4)") R4n2,R4p2
write(*,"(' Q_4,-3=',f14.4,'  Q_4,3 =',f14.4)") R4n3,R4p3
write(*,"(' Q_4,-4=',f14.4,'  Q_4,4 =',f14.4)") R4n4,R4p4
write(*,"(' Magnitude: |Q_4|=',f15.4)") dsqrt(R40**2+R4n1**2+R4p1**2+R4n2**2+R4p2**2+R4n3**2+R4p3**2+R4n4**2+R4p4**2)

if (allocated(b)) then
    ESE=ESEx+ESEy+ESEz
    write(*,"(/,a,f16.6)") " Electronic spatial extent <r^2>:",ESE
    write(*,"(' Components of <r^2>:  X=',f15.6,'  Y=',f15.6,'  Z=',f15.6)") ESEx,ESEy,ESEz
end if
end subroutine




!!------------ A general routine for obtaining energies of present orbitals in memory based on loaded Fock matrix    
subroutine calc_orb_energy
use defvar
use util
implicit real*8 (a-h,o-z)
real*8 orbene(nmo),Emat(nbasis,nbasis),tmpmat(nbasis,nbasis)

if (.not.allocated(CObasa)) then
    write(*,"(a)") " Error: To use this function, the input file must contain basis function information! See Section 2.5 of Multiwfn manual for detail"
    write(*,*) "Press ENTER button to return"
    return
end if

call loadFockfile(istat)
if (istat==1) then
	write(*,*) "Error: Unable to evaluate orbital energies!"
else
    write(*,*) "Evaluating orbital energies..."
	!Emat=matmul(matmul(transpose(CObasa),FmatA),CObasa)
    tmpmat=matmul_blas(CObasa,FmatA,nbasis,nbasis,1,0)
    Emat=matmul_blas(tmpmat,CObasa,nbasis,nbasis)
	do iorb=1,nbasis
		orbene(iorb)=Emat(iorb,iorb)
	end do
    if (allocated(CObasb)) then
	    !Emat=matmul(matmul(transpose(CObasb),FmatB),CObasb)
        tmpmat=matmul_blas(CObasb,FmatB,nbasis,nbasis,1,0)
        Emat=matmul_blas(tmpmat,CObasb,nbasis,nbasis)
	    do iorb=1,nbasis
		    orbene(nbasis+iorb)=Emat(iorb,iorb)
	    end do
    end if
	write(*,*) "Orbital energies have been successfully evaluated!"
    write(*,*)
    write(*,*) "0 Do nothing"
    write(*,*) "1 Export orbital energies to orbene.txt in current folder"
    write(*,*) "2 Replace the original orbital energies in memory by the newly evaluated ones"
    write(*,*) "3 Do both 1 and 2"
    read(*,*) isel
    if (isel==1.or.isel==3) then
        open(10,file="orbene.txt")
        if (wfntype==0.or.wfntype==2.or.wfntype==3) then
            do iorb=1,nbasis
                write(10,"(i7,'  Occ=',f8.4,'  E=',f16.8,' Hartree',f12.4,' eV')") iorb,MOocc(iorb),orbene(iorb),orbene(iorb)*au2eV
            end do
        else
            write(10,*) "===== Alpha orbitals ====="
            do iorb=1,nbasis
                write(10,"(i7,'  Occ=',f8.4,'  E=',f16.8,' Hartree',f12.4,' eV')") iorb,MOocc(iorb),orbene(iorb),orbene(iorb)*au2eV
            end do
            write(10,*)
            write(10,*) "===== Beta orbitals ====="
            do iorb=1,nbasis
                write(10,"(i7,'  Occ=',f8.4,'  E=',f16.8,' Hartree',f12.4,' eV')") iorb,MOocc(nbasis+iorb),orbene(nbasis+iorb),orbene(nbasis+iorb)*au2eV
            end do
        end if
        close(10)
        write(*,*) "The new orbital energies have been exported to orbene.txt in current folder!"
    end if
    if (isel==2.or.isel==3) then
        MOene=orbene
        write(*,*) "The original orbital energies in memory have been replaced by the new ones!"
    end if
end if
end subroutine





!!------- Generate randomly displaced geometries
subroutine displace_geom
use defvar
use util
implicit real*8 (a-h,o-z)
character c2000tmp*2000,c80tmp*80
integer atmlist(ncenter)

write(*,*)
write(*,*) " ------------------ Generate randomly displaced geometries ------------------"
write(*,*) "Input index of the atoms that you want to randomly displace, e.g. 2,3,7-10"
write(*,*) "To choose the whole system, press ENTER button directly"
write(*,*) "To exit, input ""q"""
read(*,"(a)") c2000tmp
if (c2000tmp==" ".or.index(c2000tmp,'a')/=0) then
    nsel=ncenter
    forall(i=1:nsel) atmlist(i)=i
else if (c2000tmp=='q') then
    return
else
    call str2arr(c2000tmp,nsel,atmlist)
end if

write(*,*) "Displace which Cartesian coordinates?"
write(*,*) "1 X coordinate"
write(*,*) "2 Y coordinate"
write(*,*) "3 Z coordinate"
write(*,*) "4 X and Y coordinates"
write(*,*) "5 Y and Z coordinates"
write(*,*) "6 X and Z coordinates"
write(*,*) "7 X, Y and Z coordinates"
read(*,*) itype

write(*,*) "Input standard variation of displacement in Angstrom, e.g. 0.01"
write(*,*) "If you press ENTER button directly, 0.03 Angstrom will be used"
read(*,"(a)") c80tmp
if (c80tmp==" ") then
    stdvar=0.03D0
else
    read(c80tmp,*) stdvar
end if
stdvar=stdvar/b2a

write(*,*) "Generate how many geometries? e.g. 4"
write(*,*) "If you press ENTER button directly, only one geometry will be generated"
read(*,"(a)") c80tmp
if (c80tmp==" ") then
    numgen=1
else
    read(c80tmp,*) numgen
end if

open(10,file="new.xyz",status="replace")
do igen=1,numgen
    do i=1,nsel
        iatm=atmlist(i)
        !Use basic form of Box–Muller transform to generate random numbers &
        !satisfying normal distribution (https://en.wikipedia.org/wiki/Box%E2%80%93Muller_transform)
        CALL RANDOM_NUMBER(ran1)
        CALL RANDOM_NUMBER(ran2)
        CALL RANDOM_NUMBER(ran3)
        tmp=stdvar*dsqrt(-2*log(ran1))
        pertx=0
        perty=0
        pertz=0
        if (itype==1.or.itype==4.or.itype==6.or.itype==7) pertx=tmp*cos(2*pi*ran2)
        if (itype==2.or.itype==4.or.itype==5.or.itype==7) perty=tmp*sin(2*pi*ran2)
        if (itype==3.or.itype==5.or.itype==6.or.itype==7) pertz=tmp*cos(2*pi*ran3)
        a(iatm)%x=a(iatm)%x+pertx
        a(iatm)%y=a(iatm)%y+perty
        a(iatm)%z=a(iatm)%z+pertz
        if (numgen==1) write(*,"(' Moved',i6,'(',a,') by X:',f9.5,'  Y:',f9.5,'  Z:',f9.5,'  Total:',f9.5,' Ang')") &
        iatm,a(iatm)%name,pertx*b2a,perty*b2a,pertz*b2a,dsqrt(pertx**2+perty**2+pertz**2)*b2a
    end do
    write(10,"(i6)") ncenter
    write(10,"(' Geometry',i10,' Generated by Multiwfn')") igen
    do i=1,ncenter
	    write(10,"(a,3f16.8)") a(i)%name,a(i)%x*b2a,a(i)%y*b2a,a(i)%z*b2a
    end do
    a%x=a_org%x
    a%y=a_org%y
    a%z=a_org%z
end do
close(10)

write(*,*)
if (numgen==1) then
    write(*,*) "Done! The displaced geometry has been updated to new.xyz in current folder"
else
    write(*,*) "Done! The displaced geometries have been updated to new.xyz in current folder"
end if
end subroutine




!!---------- Geometry relevant operations on the present system
subroutine geom_operation
use defvar
use deftype
use GUI
use util
implicit real*8 (a-h,o-z)
integer,allocatable :: fragsel(:),iffrag(:)
integer nfragsel,itransformed,iwfntrans
character c200tmp*200,c2000tmp*2000,selectyn
real*8 mat(3,3),matt1(3,3),matt2(3,3),Rmat(3,3)
real*8 vec(3),vec2(3),vecr(1,3),vecc(3,1) !vector, row vector, column vector
type(atomtype),allocatable :: a_old(:)
type(atomtype) atmp
real*8 inertia(3,3),eigvecmat(3,3),eigvalarr(3)
real*8 rcoord(3),fcoord(3),nelec_init
integer,allocatable :: tmparr(:),intarr(:)
real*8,allocatable :: fcoordall(:,:)

allocate(intarr(ncenter),fragsel(ncenter),iffrag(ncenter)) !Should be reallocated when number of atoms changes
nelec_init=nelec
iwfntrans=0

if (allocated(b)) then
    if (ifPBC==0) then
        write(*,"(/,a)") " NOTE: For non-periodic systems, whole-system orthogonal reorientations/inversions (options 3-11) &
        &will also correspondingly transform the wavefunction. Other operations only change geometry"
    else
        write(*,"(/,a)") " NOTE: For periodic systems, this function only changes geometry, the wavefunction will not be correspondingly affected"
    end if
end if

do while(.true.)
    if (size(intarr)/=ncenter) then
        deallocate(intarr,fragsel,iffrag)
        allocate(intarr(ncenter),fragsel(ncenter),iffrag(ncenter))
    end if
    write(*,*)
    write(*,*) "      ----------------- Geometry relevant operations -----------------"
    write(*,*) "-10 Return"
    if (iwfntrans==0) then
        write(*,*) "-9 Restore the original geometry"
    else
        write(*,*) "-9 Restore the original geometry (disabled)"
    end if
    write(*,*) "-3 Output system to .gjf file   -4 Output system to .cif file"
    write(*,*) "-1 Output system to .xyz file   -2 Output system to .pdb file"
    write(*,*) " 0 Visualize current geometry"
    write(*,*) " 1 Translate selected atoms according to a translation vector"
    write(*,*) " 2 Translate the system such that the center of selected atoms is at origin"
    write(*,*) " 3 Rotate selected atoms around a Cartesian axis or a bond"
    write(*,*) " 4 Rotate selected atoms by applying a given rotation matrix"
    write(*,*) " 5/6 Make a bond/vector parallel to a vector or Cartesian axis"
    write(*,*) " 7 Make electric dipole moment parallel to a vector or Cartesian axis"
    write(*,*) " 8 Make longest axis of selected atoms parallel to a vector or Cartesian axis"
    write(*,*) " 9/10 Mirror/center inversion for selected atoms"
    write(*,*) "11 Make the plane defined by selected atoms parallel to a Cartesian plane"
    if (ifPBC>0) then
        write(*,*) "12 Scale Cartesian coordinates of selected atoms and cell vectors"
    else
        write(*,*) "12 Scale Cartesian coordinates of selected atoms"
    end if
    write(*,*) "13 Reorder atom sequence"
    write(*,*) "15 Add an atom     16 Remove some atoms      17 Crop some atoms"
    write(*,*) "18 Generate randomly displaced geometries"
    if (ifPBC>0) then
        write(*,*) "19 Translate and duplicate cell (constructing supercell)"
        write(*,*) "20 Make truncated molecules by cell boundary whole"
        write(*,*) "21 Scale cell length and atom coordinates correspondingly"
        write(*,*) "22 Wrap all atoms outside the cell into the cell"
        write(*,*) "23 Translate system along cell axes by given distances"
        write(*,*) "24 Translate system to center selected part in the cell"
        write(*,*) "25 Extract a molecular cluster (central molecule + neighbouring ones)"
        write(*,*) "26 Set cell information      27 Add boundary atoms     28 Axes interconversion"
        write(*,*) "29 Transform to orthogonal cell   30 Transform cell by a matrix"
        write(*,*) "31 Reduce to primitive cell       32 Cleave surface slab"
        write(*,*) "33 Build heterostructure from two periodic structures"
    else
        write(*,*) "40 Symmetrizing to a point group"
    end if
    read(*,*) isel
    
    if (isel==-10) then
        return
    else if (isel==-9) then
        if (iwfntrans==1) then
            write(*,"(a)") " Error: Restoring the original geometry is disabled because the wavefunction has already been transformed!"
            write(*,*) "Press ENTER button to continue"
            read(*,*)
            cycle
        end if
        deallocate(a)
        if (allocated(connmat)) deallocate(connmat)
        ncenter=ncenter_org
        allocate(a(ncenter))
        a=a_org
        ifPBC=ifPBC_org
        cellv1=cellv1_org
        cellv2=cellv2_org
        cellv3=cellv3_org
        call init_PBC
        nelec=nelec_init
        if (allocated(fragatm)) deallocate(fragatm)
        allocate(fragatm(ncenter))
        nfragatm=ncenter
        forall (i=1:nfragatm) fragatm(i)=i
        write(*,*) "Current geometry has been restored to the original one"
    else if (isel==-4) then
        if (ifPBC<3) then
            write(*,*) "Error: This function can only be used for three-dimension periodic systems"
            write(*,*) "Press ENTER button to continue"
            read(*,*)
            cycle
        else
            call outcif_wrapper
        end if
    else if (isel==-3) then
    	    call outgjf_wrapper
    else if (isel==-2) then
    	    call outpdb_wrapper
    else if (isel==-1) then
	    call outxyz_wrapper
    else if (isel==0) then
        if (ncenter<=300) then
            write(*,*) "Atom list:"
		    call showcoordA(0)
        else
			write(*,"(a)") " Note: There are more than 300 atoms, so their information is not shown here now. &
            &To print, in the manu bar please select ""Tools"" - ""Print XYZ coordinates"""
        end if
        call drawmolgui
        
    else if (isel==1) then !Translate selected part
        write(*,*) "Input indices of the atoms you want to translate, e.g. 2,3,7-10"
        write(*,*) "If press ENTER button directly, the whole system will be selected"
        read(*,"(a)") c2000tmp
        if (c2000tmp==" ") then
            forall(iatm=1:ncenter) fragsel(iatm)=iatm
            nfragsel=ncenter
        else
            call str2arr(c2000tmp,nfragsel,fragsel)
        end if
        write(*,*) "Input X, Y, Z of translation vector in Angstrom, e.g. 2.3,1.05,-3.24"
        read(*,*) vec
        vec=vec/b2a
        do idx=1,nfragsel
            iatm=fragsel(idx)
            a(iatm)%x=a(iatm)%x+vec(1)
            a(iatm)%y=a(iatm)%y+vec(2)
            a(iatm)%z=a(iatm)%z+vec(3)
        end do
        write(*,*) "Done! The geometry as been updated"
        
    else if (isel==2) then !Move center of selected part to origin
        write(*,*) "Choose center type:"
        write(*,*) "1 Center of geometry"
        write(*,*) "2 Center of mass"
        write(*,*) "3 Center of nuclear charges"
        read(*,*) icentype
        
        write(*,*) "Input indices of the atoms for which the center will be defined, e.g. 2,3,7-10"
        write(*,*) "If press ENTER button directly, the whole system will be selected"
        write(*,*) "Note: The whole system will be translated"
        read(*,"(a)") c2000tmp
        if (c2000tmp==" ") then
            forall(iatm=1:ncenter) fragsel(iatm)=iatm
            nfragsel=ncenter
        else
            call str2arr(c2000tmp,nfragsel,fragsel)
        end if
        
        if (icentype==1) then
            vec(1)=sum(a(fragsel(1:nfragsel))%x)/nfragsel
            vec(2)=sum(a(fragsel(1:nfragsel))%y)/nfragsel
            vec(3)=sum(a(fragsel(1:nfragsel))%z)/nfragsel
        else if (icentype==2) then
            totmass=sum(atmwei(a(fragsel(1:nfragsel))%index))
            vec(1)=sum(a(fragsel(1:nfragsel))%x*atmwei(a(fragsel(1:nfragsel))%index))/totmass
            vec(2)=sum(a(fragsel(1:nfragsel))%y*atmwei(a(fragsel(1:nfragsel))%index))/totmass
            vec(3)=sum(a(fragsel(1:nfragsel))%z*atmwei(a(fragsel(1:nfragsel))%index))/totmass
        else if (icentype==3) then
            totchg=sum(a(fragsel(1:nfragsel))%charge)
            vec(1)=sum(a(fragsel(1:nfragsel))%x*a(fragsel(1:nfragsel))%charge)/totchg
            vec(2)=sum(a(fragsel(1:nfragsel))%y*a(fragsel(1:nfragsel))%charge)/totchg
            vec(3)=sum(a(fragsel(1:nfragsel))%z*a(fragsel(1:nfragsel))%charge)/totchg
        end if
        write(*,"(' X, Y, Z coordinate of the center:',3f12.6,' Bohr')") vec
        
        do iatm=1,ncenter
            a(iatm)%x=a(iatm)%x-vec(1)
            a(iatm)%y=a(iatm)%y-vec(2)
            a(iatm)%z=a(iatm)%z-vec(3)
        end do
        write(*,*) "Done! The geometry as been updated"
            
    else if (isel==3) then !Rotate selected part
        write(*,*) "Input indices of the atoms you want to rotate, e.g. 2,3,7-10"
        write(*,*) "If pressing ENTER button directly, the whole system will be selected"
        read(*,"(a)") c2000tmp
        if (c2000tmp==" ") then
            forall(iatm=1:ncenter) fragsel(iatm)=iatm
            nfragsel=ncenter
        else
            call str2arr(c2000tmp,nfragsel,fragsel)
        end if
        write(*,*) "How to rotate?"
        write(*,*) "1 Rotate around X axis"
        write(*,*) "2 Rotate around Y axis"
        write(*,*) "3 Rotate around Z axis"
        write(*,*) "4 Rotate around a bond"
        write(*,*) "5 Rotate around a specific vector"
        read(*,*) irotsel
        if (irotsel>=1.and.irotsel<=5) then
            write(*,*) "Rotate how many degrees? e.g. 132  (may be negative)"
            read(*,*) rotdeg
        end if
        
        if (irotsel==1) then
            call get_rotmat_aroundXYZ(0D0,0D0,rotdeg,mat)
        else if (irotsel==2) then
            call get_rotmat_aroundXYZ(0D0,rotdeg,0D0,mat)
        else if (irotsel==3) then
            call get_rotmat_aroundXYZ(rotdeg,0D0,0D0,mat)
        else if (irotsel==4) then
            write(*,*) "Input indices of two atoms to define the bond, e.g. 4,6"
            read(*,*) iatm,jatm
            vec(1)=a(jatm)%x-a(iatm)%x
            vec(2)=a(jatm)%y-a(iatm)%y
            vec(3)=a(jatm)%z-a(iatm)%z
            call get_rotmat_aroundvec(vec,rotdeg,mat)
        else if (irotsel==5) then
            write(*,*) "Input X,Y,Z component of the vector, e.g. -1.05,0.26,8.3"
            read(*,*) vec(:)
            call get_rotmat_aroundvec(vec,rotdeg,mat)
        end if
        write(*,*) "Rotation matrix applied to coordinates of selected atoms:"
        write(*,"(3f16.8)") mat(1,:)
        write(*,"(3f16.8)") mat(2,:)
        write(*,"(3f16.8)") mat(3,:)
        write(*,*)
        !Apply rotation matrix
        do idx=1,nfragsel
            iatm=fragsel(idx)
            vecc(1,1)=a(iatm)%x;vecc(2,1)=a(iatm)%y;vecc(3,1)=a(iatm)%z
            vecc=matmul(mat,vecc)
            a(iatm)%x=vecc(1,1);a(iatm)%y=vecc(2,1);a(iatm)%z=vecc(3,1)
        end do
        write(*,*) "Done! The geometry has been updated"
        if (allocated(b).and.irotsel>=1.and.irotsel<=5) then
            if (is_all_atoms(fragsel,nfragsel,ncenter)) then
                call transwfn_orth(mat,iwfntrans)
            else
                write(*,"(a)") " Note: Only a subset of atoms was rotated, so the wavefunction was NOT transformed"
            end if
        end if
        
    else if (isel==4) then !Rotate the selected part by applying a given rotation matrix
        write(*,*) "Input indices of the atoms you want to apply rotation matrix, e.g. 2,3,7-10"
        write(*,*) "If press ENTER button directly, the whole system will be selected"
        read(*,"(a)") c2000tmp
        if (c2000tmp==" ") then
            forall(iatm=1:ncenter) fragsel(iatm)=iatm
            nfragsel=ncenter
        else
            call str2arr(c2000tmp,nfragsel,fragsel)
        end if
        write(*,*) "Input XX,XY,XZ of rotation matrix"
        read(*,*) mat(1,:)
        write(*,*) "Input YX,YY,YZ of rotation matrix"
        read(*,*) mat(2,:)
        write(*,*) "Input ZX,ZY,ZZ of rotation matrix"
        read(*,*) mat(3,:)
        write(*,*)
        write(*,*) "How to apply the rotation matrix (mat)?"
        write(*,*) "1 v_new = mat * v_old  (v is column vector of coordinates)"
        write(*,*) "2 v_new = v_old * mat  (v is row vector of coordinates)"
        !write(*,"(a)") " Note: Option 1 corresponds to common situation. However, if your purpose is to apply the &
        !&eigenvector matrix of Hessian printed by Multiwfn as rotation matrix to eliminate its non-diagonal terms, you should choose 2"
        read(*,*) iapply
        
        do idx=1,nfragsel
            iatm=fragsel(idx)
            if (iapply==1) then
                vecc(1,1)=a(iatm)%x;vecc(2,1)=a(iatm)%y;vecc(3,1)=a(iatm)%z
                vecc=matmul(mat,vecc)
                a(iatm)%x=vecc(1,1);a(iatm)%y=vecc(2,1);a(iatm)%z=vecc(3,1)
            else
                vecr(1,1)=a(iatm)%x;vecr(1,2)=a(iatm)%y;vecr(1,3)=a(iatm)%z
                vecr=matmul(vecr,mat)
                a(iatm)%x=vecr(1,1);a(iatm)%y=vecr(1,2);a(iatm)%z=vecr(1,3)
            end if
        end do
        write(*,*) "Done! The geometry has been updated"
        if (allocated(b)) then
            if (is_all_atoms(fragsel,nfragsel,ncenter)) then
                if (iapply==1) then
                    Rmat=mat
                else
                    Rmat=transpose(mat)
                end if
                call transwfn_orth(Rmat,iwfntrans)
            else
                write(*,"(a)") " Note: Only a subset of atoms was transformed, so the wavefunction was not transformed"
            end if
        end if
        
    else if (isel==5.or.isel==6.or.isel==7.or.isel==8) then !Reorientate the system to make a bond / vector / dipole moment / longest axis parallel to a vector
        if (isel==5) then
            write(*,*) "Input indices of two atoms to define the bond, e.g. 4,6"
            read(*,*) iatm,jatm
            vec(1)=a(jatm)%x-a(iatm)%x
            vec(2)=a(jatm)%y-a(iatm)%y
            vec(3)=a(jatm)%z-a(iatm)%z
            write(*,"(' X,Y,Z of the bond vector:',3f12.6)") vec
        else if (isel==6) then
            write(*,*) "Input X,Y,Z component of the vector, e.g. -1.05,0.26,8.3"
            read(*,*) vec(:)
        else if (isel==7) then
            if (.not.allocated(b)) then
                write(*,"(a)") " Error: Wavefunction information is not provided by your input file, this function does not work!"
                write(*,*) "Press ENTER button to continue"
                read(*,*)
                cycle
            end if
            call get_dipole_moment(vec)
            write(*,"(' X,Y,Z of the dipole moment:',3f12.6,' a.u.')") vec
        else if (isel==8) then
            write(*,*) "Input indices of the atoms for which the longest axis will be determined"
            write(*,*) "For example, 2,3,7-10,15"
            write(*,*) "If press ENTER button directly, the whole system will be selected"
            read(*,"(a)") c2000tmp
            if (c2000tmp==" ") then
                forall(iatm=1:ncenter) fragsel(iatm)=iatm
                nfragsel=ncenter
            else
                call str2arr(c2000tmp,nfragsel,fragsel)
            end if
            totmass=sum(atmwei(a(fragsel(1:nfragsel))%index))
            cenmassx=sum( a(fragsel(1:nfragsel))%x*atmwei(a(fragsel(1:nfragsel))%index) )/totmass
            cenmassy=sum( a(fragsel(1:nfragsel))%y*atmwei(a(fragsel(1:nfragsel))%index) )/totmass
            cenmassz=sum( a(fragsel(1:nfragsel))%z*atmwei(a(fragsel(1:nfragsel))%index) )/totmass
            inertia(1,1)=sum(atmwei(a(fragsel(1:nfragsel))%index)*( (a(fragsel(1:nfragsel))%y-cenmassy)**2+(a(fragsel(1:nfragsel))%z-cenmassz)**2) )*b2a*b2a
            inertia(2,2)=sum(atmwei(a(fragsel(1:nfragsel))%index)*( (a(fragsel(1:nfragsel))%x-cenmassx)**2+(a(fragsel(1:nfragsel))%z-cenmassz)**2) )*b2a*b2a
            inertia(3,3)=sum(atmwei(a(fragsel(1:nfragsel))%index)*( (a(fragsel(1:nfragsel))%x-cenmassx)**2+(a(fragsel(1:nfragsel))%y-cenmassy)**2) )*b2a*b2a
            inertia(1,2)=-sum(atmwei(a(fragsel(1:nfragsel))%index)*(a(fragsel(1:nfragsel))%x-cenmassx)*(a(fragsel(1:nfragsel))%y-cenmassy))*b2a*b2a
            inertia(2,1)=inertia(1,2)
            inertia(1,3)=-sum(atmwei(a(fragsel(1:nfragsel))%index)*(a(fragsel(1:nfragsel))%x-cenmassx)*(a(fragsel(1:nfragsel))%z-cenmassz))*b2a*b2a
            inertia(3,1)=inertia(1,3)
            inertia(2,3)=-sum(atmwei(a(fragsel(1:nfragsel))%index)*(a(fragsel(1:nfragsel))%y-cenmassy)*(a(fragsel(1:nfragsel))%z-cenmassz))*b2a*b2a
            inertia(3,2)=inertia(2,3)
            call diagmat(inertia,eigvecmat,eigvalarr,300,1D-12)
            tmpval=eigvalarr(1)
            vec=eigvecmat(:,1)
            do i=2,3
                if (eigvalarr(i)<tmpval) then
                    tmpval=eigvalarr(i)
                    vec=eigvecmat(:,i)
                end if
            end do
            write(*,"(' X,Y,Z of the longest axis of selected atoms:',3f12.6)") vec
        end if
        write(*,*)
        write(*,*) "1: Parallel to X axis"
        write(*,*) "2: Parallel to Y axis"
        write(*,*) "3: Parallel to Z axis"
        write(*,*) "4: Parallel to a given vector"
        read(*,*) iaxis
        vec2=0
        if (iaxis==1) then
            vec2(1)=1
        else if (iaxis==2) then
            vec2(2)=1
        else if (iaxis==3) then
            vec2(3)=1
        else if (iaxis==4) then
            write(*,*) "Input the vector, e.g. 2.5,0,-0.2"
            read(*,*) vec2
        end if
        
        !Generate rotation matrix
        vec=vec/dsqrt(sum(vec**2)) !Normalize
        vec2=vec2/dsqrt(sum(vec2**2)) !Normalize
        call rotmat_vec1_vec2(vec,vec2,mat)
        write(*,*) "Rotation matrix applied to coordinates of selected atoms:"
        write(*,"(3f16.8)") mat(1,:)
        write(*,"(3f16.8)") mat(2,:)
        write(*,"(3f16.8)") mat(3,:)
        write(*,*)
        !Apply rotation matrix
        do iatm=1,ncenter
            vecc(1,1)=a(iatm)%x;vecc(2,1)=a(iatm)%y;vecc(3,1)=a(iatm)%z
            vecc=matmul(mat,vecc)
            a(iatm)%x=vecc(1,1);a(iatm)%y=vecc(2,1);a(iatm)%z=vecc(3,1)
        end do
        write(*,*) "Done! The geometry has been updated"
        if (allocated(b)) call transwfn_orth(mat,iwfntrans)
        
    else if (isel==9) then !Mirror invertion for selected atoms
        write(*,*) "Input indices of the atoms you want to perform mirror inversion, e.g. 2,3,7-10"
        write(*,*) "If press ENTER button directly, the whole system will be selected"
        read(*,"(a)") c2000tmp
        if (c2000tmp==" ") then
            forall(iatm=1:ncenter) fragsel(iatm)=iatm
            nfragsel=ncenter
        else
            call str2arr(c2000tmp,nfragsel,fragsel)
        end if
        write(*,*) "How to invert?"
        write(*,*) "1 Invert with respect to XY plane"
        write(*,*) "2 Invert with respect to YZ plane"
        write(*,*) "3 Invert with respect to XZ plane"
        read(*,*) iinvsel
        !Apply inversion
        do idx=1,nfragsel
            iatm=fragsel(idx)
            if (iinvsel==1) then
                a(iatm)%z=-a(iatm)%z
            else if (iinvsel==2) then
                a(iatm)%x=-a(iatm)%x
            else if (iinvsel==3) then
                a(iatm)%y=-a(iatm)%y
            end if
        end do
        write(*,*) "Done! The geometry has been updated"
        if (allocated(b).and.iinvsel>=1.and.iinvsel<=3) then
            if (is_all_atoms(fragsel,nfragsel,ncenter)) then
                Rmat=0D0
                Rmat(1,1)=1D0; Rmat(2,2)=1D0; Rmat(3,3)=1D0
                if (iinvsel==1) Rmat(3,3)=-1D0
                if (iinvsel==2) Rmat(1,1)=-1D0
                if (iinvsel==3) Rmat(2,2)=-1D0
                call transwfn_orth(Rmat,iwfntrans)
            else
                write(*,"(a)") " Note: Only a subset of atoms was inverted, so the wavefunction was NOT transformed"
            end if
        end if
        
    else if (isel==10) then !Center invertion for selected atoms
        write(*,*) "Input indices of the atoms you want to perform center inversion, e.g. 2,3,7-10"
        write(*,*) "If press ENTER button directly, the whole system will be selected"
        read(*,"(a)") c2000tmp
        if (c2000tmp==" ") then
            forall(iatm=1:ncenter) fragsel(iatm)=iatm
            nfragsel=ncenter
        else
            call str2arr(c2000tmp,nfragsel,fragsel)
        end if
        do idx=1,nfragsel
            iatm=fragsel(idx)
            a(iatm)%x=-a(iatm)%x
            a(iatm)%y=-a(iatm)%y
            a(iatm)%z=-a(iatm)%z
        end do
        write(*,*) "Done! The geometry has been updated"
        if (allocated(b)) then
            if (is_all_atoms(fragsel,nfragsel,ncenter)) then
                Rmat=0D0
                Rmat(1,1)=-1D0; Rmat(2,2)=-1D0; Rmat(3,3)=-1D0
                call transwfn_orth(Rmat,iwfntrans)
            else
                write(*,"(a)") " Note: Only a subset of atoms was inverted, so the wavefunction was not transformed"
            end if
        end if
        
    else if (isel==11) then !Make the plane defined by selected atoms parallel to a Cartesian plane
        write(*,*) "Input indices of the atoms you want to fit a plane, e.g. 2,3,7-10"
        write(*,*) "If press ENTER button directly, the whole system will be selected"
        read(*,"(a)") c2000tmp
        if (c2000tmp==" ") then
            forall(iatm=1:ncenter) fragsel(iatm)=iatm
            nfragsel=ncenter
        else
            call str2arr(c2000tmp,nfragsel,fragsel)
        end if
        call ptsfitplane(fragsel(1:nfragsel),nfragsel,xnor,ynor,znor,rnouse,rmsfit)
        write(*,"(' RMS error of the plane fitting:',f12.6,' Angstrom')") rmsfit*b2a
        facnorm=sqrt(xnor**2+ynor**2+znor**2)
        vec(1)=xnor/facnorm !Normalize normal vector
        vec(2)=ynor/facnorm
        vec(3)=znor/facnorm
        write(*,"(' X, Y and Z of the unit normal vector is',3f13.8)") xnor,ynor,znor
        write(*,*)
        write(*,*) "Choose the plane to which the fitted plane will be parallel to"
        write(*,*) "1: XY"
        write(*,*) "2: YZ"
        write(*,*) "3: XZ"
        read(*,*) iple
        vec2=0
        if (iple==1) then
            vec2(3)=1
        else if (iple==2) then
            vec2(1)=1
        else if (iple==3) then
            vec2(2)=1
        end if
        
        !Generate rotation matrix
        vec=vec/dsqrt(sum(vec**2)) !Normalize
        call rotmat_vec1_vec2(vec,vec2,mat)
        write(*,*) "Rotation matrix applied to coordinates of selected atoms:"
        write(*,"(3f16.8)") mat(1,:)
        write(*,"(3f16.8)") mat(2,:)
        write(*,"(3f16.8)") mat(3,:)
        write(*,*)
        !Apply rotation matrix
        do iatm=1,ncenter
            vecc(1,1)=a(iatm)%x;vecc(2,1)=a(iatm)%y;vecc(3,1)=a(iatm)%z
            vecc=matmul(mat,vecc)
            a(iatm)%x=vecc(1,1);a(iatm)%y=vecc(2,1);a(iatm)%z=vecc(3,1)
        end do
        write(*,*) "Done! The geometry has been updated"
        if (allocated(b)) call transwfn_orth(mat,iwfntrans)
    
    else if (isel==12) then !Scale Cartesian coordinate of selected atoms
        write(*,*) "Input indices of the atoms you want to scale coordinates, e.g. 2,3,7-10"
        write(*,*) "If press ENTER button directly, the whole system will be selected"
        read(*,"(a)") c2000tmp
        if (c2000tmp==" ") then
            forall(iatm=1:ncenter) fragsel(iatm)=iatm
            nfragsel=ncenter
        else
            call str2arr(c2000tmp,nfragsel,fragsel)
        end if
        write(*,*) "Scale which coordinates? Input the corresponding index, e.g. 2"
        write(*,*) "0: All"
        write(*,*) "1: X"
        write(*,*) "2: Y"
        write(*,*) "3: Z"
        read(*,*) icoord
        write(*,*) "Input scale factor, e.g. 0.95"
        read(*,*) scltmp
        do idx=1,nfragsel
            iatm=fragsel(idx)
            if (icoord==0.or.icoord==1) a(iatm)%x=scltmp*a(iatm)%x
            if (icoord==0.or.icoord==2) a(iatm)%y=scltmp*a(iatm)%y
            if (icoord==0.or.icoord==3) a(iatm)%z=scltmp*a(iatm)%z
        end do
        write(*,*) "Done! The geometry as been updated"
        if (ifPBC>0) then
            write(*,"(/,a)") " Also scale corresponding Cartesian component of all cell vectors? (y/n)"
            write(*,"(a)") " (For example, if you have chosen to scale X coordinates before, then X component of all cell vectors will also be scaled)"
            read(*,*) selectyn
            if (selectyn=='y'.or.selectyn=='Y') then
                if (icoord==0.or.icoord==1) then
                    cellv1(1)=cellv1(1)*scltmp
                    cellv2(1)=cellv2(1)*scltmp
                    cellv3(1)=cellv3(1)*scltmp
                end if
                if (icoord==0.or.icoord==2) then
                    cellv1(2)=cellv1(2)*scltmp
                    cellv2(2)=cellv2(2)*scltmp
                    cellv3(2)=cellv3(2)*scltmp
                end if
                if (icoord==0.or.icoord==3) then
                    cellv1(3)=cellv1(3)*scltmp
                    cellv2(3)=cellv2(3)*scltmp
                    cellv3(3)=cellv3(3)*scltmp
                end if
                write(*,*) "Cell vectors have been scaled"
            end if
        end if
        
    else if (isel==13) then !Reorder atom sequence
        if (allocated(b)) write(*,"(a,/)") " Notice: Wavefunction information will not be correspondingly updated if you use this function to reorder atoms"
        write(*,*) "How to reorder atom sequence?"
        write(*,*) "-1 Reverse order of all atoms"
        write(*,*) "0 Return"
        write(*,*) "1 Reorder according to X coordinate (small to large)"
        write(*,*) "2 Reorder according to Y coordinate (small to large)"
        write(*,*) "3 Reorder according to Z coordinate (small to large)"
        write(*,*) "4 Reorder according to bonding (making indices contiguous in every fragment)"
        write(*,*) "5 Reorder according to element index (large to small)"
        write(*,*) "6 Put hydrogens at the end"
        write(*,*) "7 Exchange two atoms"
        write(*,*) "8 Reorder atoms according to a given list"
        write(*,*) "9 Put specific atoms prior to others"
        read(*,*) imode
        
        if (imode==-1) then
            do iatm=1,int(ncenter/2)
                jatm=ncenter-iatm+1
                atmp=a(iatm)
                a(iatm)=a(jatm)
                a(jatm)=atmp
            end do
        else if (imode==1.or.imode==2.or.imode==3) then
            allocate(a_old(ncenter))
            a_old=a
            forall(i=1:ncenter) intarr(i)=i
            if (imode==1) call sortr8(a(:)%x,list=intarr)
            if (imode==2) call sortr8(a(:)%y,list=intarr)
            if (imode==3) call sortr8(a(:)%z,list=intarr)
            do iatm=1,ncenter
                a(iatm)=a_old(intarr(iatm))
            end do
            deallocate(a_old)
        else if (imode==4) then
            iatm=1
            nassign=0
            intarr=1 !intarr(i)=1 means atom i has not been assigned into fragment
            allocate(a_old(ncenter))
            a_old=a
            do while(.true.)
                call getfragatoms(iatm,iffrag)
                do jatm=1,ncenter
                    if (iffrag(jatm)==1) then !jatm is in the newly chosen fragment
                        nassign=nassign+1
                        a(nassign)=a_old(jatm)
                        intarr(jatm)=0
                    end if
                end do
                if (nassign==ncenter) exit
                do iatm=1,ncenter
                    if (intarr(iatm)==1) exit
                end do
            end do
            deallocate(a_old)
            if (allocated(connmat)) deallocate(connmat) !getfragatoms generated connmat, while after changing order, the relationship is no longer valid
        else if (imode==5) then
            do iatm=1,ncenter
                do jatm=iatm+1,ncenter
                    if (a(iatm)%index<a(jatm)%index) then
                        atmp=a(iatm)
                        a(iatm)=a(jatm)
                        a(jatm)=atmp
                    end if
                end do
            end do
        else if (imode==6) then
            allocate(a_old(ncenter))
            a_old=a
            itmp=0
            do iatm=1,ncenter
                if (a_old(iatm)%index/=1) then
                    itmp=itmp+1
                    a(itmp)=a_old(iatm)
                end if
            end do
            do iatm=1,ncenter
                if (a_old(iatm)%index==1) then
                    itmp=itmp+1
                    a(itmp)=a_old(iatm)
                end if
            end do
            deallocate(a_old)
        else if (imode==7) then
            write(*,*) "Input indices of two atoms to exchange them, e.g. 5,8"
            write(*,*) "You can successively enter many times, input ""q"" can exit"
            do while(.true.)
                read(*,"(a)") c200tmp
                if (index(c200tmp,'q')/=0) then
                    exit
                else
                    read(c200tmp,*) iatm,jatm
                    atmp=a(iatm)
                    a(iatm)=a(jatm)
                    a(jatm)=atmp
                    write(*,"(i5,' and',i5,' have been exchanged')") iatm,jatm
                end if
            end do
        else if (imode==8) then
            write(*,*) "Input the path of the file containing new order, e.g. C:\new.txt"
            write(*,"(a)") " Note: The content of this file should contain indices of all atoms in new order, for example (a system containing 6 atoms):"
            write(*,*) "5"
            write(*,*) "2-4"
            write(*,*) "6"
            write(*,*) "1"
            do while(.true.)
                read(*,"(a)") c200tmp
	            inquire(file=c200tmp,exist=alive)
	            if (alive) exit
	            write(*,*) "Error: Cannot find the file, input again!"
            end do
            open(10,file=c200tmp,status="old")
            ncenter=0
            allocate(a_old(ncenter))
            a_old=a
            do while(.true.)
                read(10,"(a)",iostat=ierror) c2000tmp
                if (ierror/=0.or.c2000tmp==" ") exit
                call str2arr(c2000tmp,ntmp,intarr)
                do itmp=1,ntmp
                    iatm=intarr(itmp)
                    ncenter=ncenter+1
                    a(ncenter)=a_old(iatm)
                end do
            end do
            close(10)
            if (ncenter/=ncenter_org) then
                write(*,"(a)") " Error: The atom list does not define order of all atoms! The original atom information is restored"
                ncenter=ncenter_org
                a=a_old
                cycle
            end if
            deallocate(a_old)
        else if (imode==9) then
            write(*,*) "Input indices of the atoms, they will appear in front of others. e.g. 2,3,7-10"
            read(*,"(a)") c2000tmp
            call str2arr(c2000tmp,ntmp)
            allocate(tmparr(ntmp))
            call str2arr(c2000tmp,ntmp,tmparr)
            allocate(a_old(ncenter))
            a_old=a
            ncenter_old=ncenter
            ncenter=0
            do itmp=1,ntmp
                ncenter=ncenter+1
                a(ncenter)=a_old(tmparr(itmp))
            end do
            do iatm=1,ncenter_old
                if (all(tmparr/=iatm)) then
                    ncenter=ncenter+1
                    a(ncenter)=a_old(iatm)
                end if
            end do
            deallocate(a_old)
        end if
        write(*,*) "Done!"
        
    else if (isel==15) then !Add an atom
        write(*,*) "Input element of the newly added atom, e.g. Fe"
        read(*,*) c200tmp
        call elename2idx(c200tmp,iele)
        if (iele==0) then
            write(*,*) "Error: The element cannot be recognized. Press ENTER button to return"
            read(*,*)
            cycle
        end if
        write(*,*) "Input X,Y,Z coordinate in Angstrom, e.g. 3.2,0.9,-1.5"
        read(*,*) xtmp,ytmp,ztmp
        xtmp=xtmp/b2a
        ytmp=ytmp/b2a
        ztmp=ztmp/b2a
        if (allocated(a_tmp)) deallocate(a_tmp)
        allocate(a_tmp(ncenter))
        a_tmp=a
        deallocate(a)
        ncenter=ncenter+1
        allocate(a(ncenter))
        a(1:ncenter-1)=a_tmp
        a(ncenter)%index=iele
        a(ncenter)%charge=iele
        a(ncenter)%name=ind2name(iele)
        a(ncenter)%x=xtmp
        a(ncenter)%y=ytmp
        a(ncenter)%z=ztmp
        a(ncenter)%resid=1
        a(ncenter)%resname=" "
        deallocate(a_tmp)
        write(*,*) "Done! The new atom has been added"
        
    else if (isel==16) then !Delete some atoms
        write(*,*) "Input indices of the atoms you want to remove, e.g. 2,3-5,7-10"
        read(*,"(a)") c2000tmp
        call str2arr(c2000tmp,ntmp,intarr)
        if (allocated(a_tmp)) deallocate(a_tmp)
        allocate(a_tmp(ncenter))
        a_tmp=a
        deallocate(a)
        ncenter=ncenter-ntmp
        allocate(a(ncenter))
        ncenter=0
        do iatm=1,size(a_tmp)
            if (any(intarr(1:ntmp)==iatm)) cycle
            ncenter=ncenter+1
            a(ncenter)=a_tmp(iatm)
        end do
        deallocate(a_tmp)
        write(*,"(a,i5,a)") " Done!",ntmp," atoms have been removed"
        
    else if (isel==17) then !Crop some atoms
        write(*,*) "Input indices of the atoms you want to crop, e.g. 2,3,7-10"
        write(*,*) "Note: The atoms not belonging to the selected range will be removed"
        read(*,"(a)") c2000tmp
        call str2arr(c2000tmp,ntmp,intarr)
        if (allocated(a_tmp)) deallocate(a_tmp)
        allocate(a_tmp(ncenter))
        a_tmp=a
        deallocate(a)
        ncenter=ntmp
        allocate(a(ncenter))
        do idx=1,ntmp
            iatm=intarr(idx)
            a(idx)=a_tmp(iatm)
        end do
        deallocate(a_tmp)
        write(*,"(a,i5,a)") " Done!",ntmp," atoms have been cropped"
        
    else if (isel==18) then !Generate randomly displaced geometries
        call displace_geom
    else if (isel==40) then !Symmetrizing to a point group (isolated systems only)
        if (ifPBC>0) then
            write(*,*) "Error: This function is only available for isolated (non-periodic) systems!"
            write(*,*) "Press ENTER button to continue"
            read(*,*)
            cycle
        end if
        call symm_geom_to_PG
    end if
    
    if (isel>=19.and.isel<=39.and.ifPBC==0) then !The following functions need PBC information
        write(*,"(a)") " Error: To use this function, cell information must be provided by your input file! See Section 2.9.3 of Multiwfn manual for detail"
        write(*,*) "Press ENTER button to continue"
        read(*,*)
        cycle
    end if
    if (isel==19) then !Construct supercell
        nrepli1=1;nrepli2=1;nrepli3=1
        if (ifPBC>=1) then
            write(*,*) "Input number of replicas in direction 1 (i.e. times of current cell), e.g. 3"
            write(*,*) "If inputting 1, the cell will remain unchanged in this direction"
            write(*,*) "If inputting -n, the cell will be duplicated in negative direction by n times"
            read(*,*) nrepli1
        end if
        if (ifPBC>=2) then
            write(*,*) "Input number of replicas in direction 2 (i.e. times of current cell), e.g. 2"
            write(*,*) "If inputting 1, the cell will remain unchanged in this direction"
            write(*,*) "If inputting -n, the cell will be duplicated in negative direction by n times"
            read(*,*) nrepli2
        end if
        if (ifPBC==3) then
            write(*,*) "Input number of replicas in direction 3 (i.e. times of current cell), e.g. 2"
            write(*,*) "If inputting 1, the cell will remain unchanged in this direction"
            write(*,*) "If inputting -n, the cell will be duplicated in negative direction by n times"
            read(*,*) nrepli3
        end if
        allocate(a_old(ncenter))
        a_old=a
        ncenter_old=ncenter
        deallocate(a)
        n1=nrepli1 !Actual number of replicas after processing in direction 1
        if (nrepli1<0) n1=1+abs(nrepli1)
        n2=nrepli2
        if (nrepli2<0) n2=1+abs(nrepli2)
        n3=nrepli3
        if (nrepli3<0) n3=1+abs(nrepli3)
        ncenter=ncenter_old*n1*n2*n3
        allocate(a(ncenter))
        icen=0
        do irepli1=1,n1
            do irepli2=1,n2
                do irepli3=1,n3
                    !i1,i2,i3 are translation times in direction 1,2,3
                    if (nrepli1>=1) then
                        i1=irepli1-1
                    else if (nrepli1<=-1) then
                        if (irepli1==1) then
                            i1=0 !Original cell
                        else
                            i1=-(irepli1-1)
                        end if
                    end if
                    if (nrepli2>=1) then
                        i2=irepli2-1
                    else if (nrepli2<=-1) then
                        if (irepli2==1) then
                            i2=0 !Original cell
                        else
                            i2=-(irepli2-1)
                        end if
                    end if
                    if (nrepli3>=1) then
                        i3=irepli3-1
                    else if (nrepli3<=-1) then
                        if (irepli3==1) then
                            i3=0 !Original cell
                        else
                            i3=-(irepli3-1)
                        end if
                    end if
                    call tvec_PBC(i1,i2,i3,vec)
                    a(icen+1:icen+ncenter_old)=a_old(:)
                    a(icen+1:icen+ncenter_old)%x=a_old(:)%x+vec(1)
                    a(icen+1:icen+ncenter_old)%y=a_old(:)%y+vec(2)
                    a(icen+1:icen+ncenter_old)%z=a_old(:)%z+vec(3)
                    icen=icen+ncenter_old
                end do
            end do
        end do
        cellv1=n1*cellv1
        cellv2=n2*cellv2
        cellv3=n3*cellv3
        nelec=nelec*n1*n2*n3
        deallocate(a_old)
        deallocate(fragatm,intarr)
        allocate(fragatm(ncenter),intarr(ncenter))
        nfragatm=ncenter
        forall (i=1:nfragatm) fragatm(i)=i
        write(*,*) "Done!"
        
    else if (isel==20) then !Make truncated molecules by cell boundary whole
        call makemolwhole
        
    else if (isel==21) then !Scale cell size and atom coordinates
        write(*,*) "0: Scale all cell lengths and atom coordinates correspondingly"
        if (ifPBC>=1) write(*,*) "1: Scale cell length ""a"" and atom coordinates correspondingly"
        if (ifPBC>=2) write(*,*) "2: Scale cell length ""b"" and atom coordinates correspondingly"
        if (ifPBC>=3) write(*,*) "3: Scale cell length ""c"" and atom coordinates correspondingly"
        read(*,*) iscl
        write(*,*) "Input scale factor, e.g. 0.95"
        read(*,*) sfac
        do iatm=1,ncenter
            rcoord(1)=a(iatm)%x
            rcoord(2)=a(iatm)%y
            rcoord(3)=a(iatm)%z
            call Cart2fract(rcoord,fcoord)
            if (iscl==0.or.iscl==1) fcoord(1)=fcoord(1)*sfac
            if (iscl==0.or.iscl==2) fcoord(2)=fcoord(2)*sfac
            if (iscl==0.or.iscl==3) fcoord(3)=fcoord(3)*sfac
            call fract2Cart(fcoord,rcoord)
            a(iatm)%x=rcoord(1)
            a(iatm)%y=rcoord(2)
            a(iatm)%z=rcoord(3)
        end do
        if (iscl==0.or.iscl==1) cellv1=cellv1*sfac
        if (iscl==0.or.iscl==2) cellv2=cellv2*sfac
        if (iscl==0.or.iscl==3) cellv3=cellv3*sfac
        write(*,*) "Done!"
        
    else if (isel==22) then !Wrap all atoms into the center cell
        call PBCwrap_atoms
        write(*,*) "Done!"
        
    else if (isel==23) then !Translate system along cell axes
        write(*,*) "Input translation distance in direction 1 (in Angstrom), e.g. 0.6"
        write(*,*) "The value could be either positive or negative"
        read(*,*) dist1
        dist2=0
        if (ifPBC>=2) then
            write(*,*) "Input translation distance in direction 2 (in Angstrom), e.g. 0.35"
            write(*,*) "The value could be either positive or negative"
            read(*,*) dist2
        end if
        dist3=0
        if (ifPBC==3) then
            write(*,*) "Input translation distance in direction 3 (in Angstrom), e.g. -0.79"
            write(*,*) "The value could be either positive or negative"
            read(*,*) dist3
        end if
        dist1=dist1/b2a
        dist2=dist2/b2a
        dist3=dist3/b2a
        rnorm1=dsqrt(sum(cellv1**2))
        rnorm2=dsqrt(sum(cellv2**2))
        rnorm3=dsqrt(sum(cellv3**2))
        iout=0
        do iatm=1,ncenter
            a(iatm)%x = a(iatm)%x + dist1*cellv1(1)/rnorm1 + dist2*cellv2(1)/rnorm2 + dist3*cellv3(1)/rnorm3
            a(iatm)%y = a(iatm)%y + dist1*cellv1(2)/rnorm1 + dist2*cellv2(2)/rnorm2 + dist3*cellv3(2)/rnorm3
            a(iatm)%z = a(iatm)%z + dist1*cellv1(3)/rnorm1 + dist2*cellv2(3)/rnorm2 + dist3*cellv3(3)/rnorm3
            rcoord(1)=a(iatm)%x
            rcoord(2)=a(iatm)%y
            rcoord(3)=a(iatm)%z
            call Cart2fract(rcoord,fcoord)
            if (any(fcoord(:)>1)) iout=1
        end do
        write(*,*) "Done!"
        if (iout==1) write(*,"(a)") " Warning: One or more atoms are lying outside the cell, if you want to wrap them into cell, you can use option 22"
    
    else if (isel==24) then !Translate system to center selected part in the cell
        write(*,"(a)") " Input indices of the atoms, whose geometry center will be centered in the cell by translating the whole system. e.g. 1,3,7-10"
        write(*,*) "If you press ENTER button directly, all atoms will be selected"
        read(*,"(a)") c2000tmp
        if (c2000tmp==" ") then
            allocate(tmparr(ncenter))
            ntmp=ncenter
            forall(i=1:ncenter) tmparr(i)=i
        else
            call str2arr(c2000tmp,ntmp)
            allocate(tmparr(ntmp))
            call str2arr(c2000tmp,ntmp,tmparr)
        end if
        fcoord(:)=0.5D0
        call fract2Cart(fcoord,rcoord)
        xcencell=rcoord(1)
        ycencell=rcoord(2)
        zcencell=rcoord(3)
        write(*,"(' X/Y/Z of center of cell:',3f12.6,' Bohr')") xcencell,ycencell,zcencell
        xcenfrag=sum(a(tmparr(:))%x)/ntmp
        ycenfrag=sum(a(tmparr(:))%y)/ntmp
        zcenfrag=sum(a(tmparr(:))%z)/ntmp
        write(*,"(' X/Y/Z of center of selected atoms:',3f12.6,' Bohr')") xcenfrag,ycenfrag,zcenfrag
        rmove1=xcencell-xcenfrag
        rmove2=ycencell-ycenfrag
        rmove3=zcencell-zcenfrag
        iout=0
        do iatm=1,ncenter
            a(iatm)%x = a(iatm)%x + rmove1
            a(iatm)%y = a(iatm)%y + rmove2
            a(iatm)%z = a(iatm)%z + rmove3
            rcoord(1)=a(iatm)%x
            rcoord(2)=a(iatm)%y
            rcoord(3)=a(iatm)%z
            call Cart2fract(rcoord,fcoord)
            if (any(fcoord(:)>1)) iout=1
        end do
        write(*,*) "Done!"
        if (iout==1) write(*,"(a)") " Warning: One or more atoms are lying outside the cell, if you want to wrap them into cell, you can use option 22"
    
    else if (isel==25) then !Extract a molecular cluster (central molecule + neighbouring ones)
        call extract_molclus
        
    else if (isel==26) then !Set cell information
        do while(.true.)
            write(*,*)
            call getcellabc(asize,bsize,csize,alpha,beta,gamma) !The returned a/b/csize are in Angstrom
            write(*,*) "Current cell information:"
            write(*,"(' Cell vector 1,  X=',f11.5,'  Y=',f11.5,'  Z=',f11.5,'  Angstrom')") cellv1*b2a
            if (ifPBC>1) then
                write(*,"(' Cell vector 2,  X=',f11.5,'  Y=',f11.5,'  Z=',f11.5,'  Angstrom')") cellv2*b2a
                if (ifPBC>2) write(*,"(' Cell vector 3,  X=',f11.5,'  Y=',f11.5,'  Z=',f11.5,'  Angstrom')") cellv3*b2a
            end if
            if (ifPBC==3) then
                write(*,"(' Cell angles:  Alpha=',f9.4,'  Beta=',f9.4,'  Gamma=',f9.4,' degree')") alpha,beta,gamma
                write(*,"(' Cell size:        a=',f9.4,'     b=',f9.4,'      c=',f9.4,' Angstrom')") dsqrt(sum(cellv1**2))*b2a,dsqrt(sum(cellv2**2))*b2a,dsqrt(sum(cellv3**2))*b2a
                call calc_cellvol(cellvol)
                write(*,"(' Cell volume:',f12.3,' Angstrom^3')") cellvol*b2a**3
            end if
            write(*,*)
            write(*,*) "-1 Restore to original cell information"
            write(*,*) "0 Return"
            if (ifPBC==3) then
                write(*,*) "1 Set length of a"
                write(*,*) "2 Set length of b"
                write(*,*) "3 Set length of c"
                write(*,*) "4 Set angle of alpha (angle between b and c)"
                write(*,*) "5 Set angle of beta (angle between a and c)"
                write(*,*) "6 Set angle of gamma (angle between a and b)"
            end if
            write(*,*) "7 Set cell vector 1"
            if (ifPBC>1) then
                write(*,*) "8 Set cell vector 2"
                if (ifPBC>2) then
                    write(*,*) "9 Set cell vector 3"
                end if
            end if
            if (ifPBC==3) write(*,*) "10 Align cell (make ""a"" along X-axis, and make ""ab"" parallel to XY plane)"
            !if (ifPBC==3) write(*,*) "11 Transform to orthogonal cell"
            read(*,*) isel2
            if (isel2==-1) then
                cellv1=cellv1_org
                cellv2=cellv2_org
                cellv3=cellv3_org
            else if (isel2==0) then
                exit
            end if
            if (isel2>=1.and.isel2<=6) then
                if (isel2==1) then
                    write(*,*) "Input the length of a in Angstrom, e.g. 8.32"
                    read(*,*) asize
                else if (isel2==2) then
                    write(*,*) "Input the length of b in Angstrom, e.g. 8.32"
                    read(*,*) bsize
                else if (isel2==3) then
                    write(*,*) "Input the length of c in Angstrom, e.g. 8.32"
                    read(*,*) csize
                else if (isel2==4) then
                    write(*,*) "Input angle of alpha, e.g. 84.5"
                    read(*,*) alpha
                else if (isel2==5) then
                    write(*,*) "Input angle of beta, e.g. 84.5"
                    read(*,*) beta
                else if (isel2==6) then
                    write(*,*) "Input angle of gamma, e.g. 84.5"
                    read(*,*) gamma
                end if
                call abc2cellv(asize/b2a,bsize/b2a,csize/b2a,alpha,beta,gamma)
            end if
            if (isel2==7) then
                write(*,*) "Input X/Y/Z of cell vector 1 in Angstrom, e.g. 0.84,0.2,0"
                read(*,*) cellv1
                cellv1=cellv1/b2a
            else if (isel2==8) then
                write(*,*) "Input X/Y/Z of cell vector 2 in Angstrom, e.g. 0.2,0.84,0"
                read(*,*) cellv2
                cellv2=cellv2/b2a
            else if (isel2==9) then
                write(*,*) "Input X/Y/Z of cell vector 3 in Angstrom, e.g. 0,0.2,0.84"
                read(*,*) cellv3
                cellv3=cellv3/b2a
            else if (isel2==10) then
                call getcellabc(asize,bsize,csize,alpha,beta,gamma)
                asize=asize/b2a
                bsize=bsize/b2a
                csize=csize/b2a
                call abc2cellv(asize,bsize,csize,alpha,beta,gamma)
                write(*,*) "Done!"
            else if (isel2==11) then !Transform to orthogonal cell. This is useless, because although the volume will be unchanged, the translation symmetry will be broken
                !Make b point to Y axis
                cellv2(1)=0
                cellv2(3)=0
                !Make c point to Z axis
                cellv3(1:2)=0
                write(*,*) "Done!"
            end if
        end do
        
    else if (isel==27) then !Add boundary atoms
        ncenter_old=ncenter
        call construct_atmp_withbound(ncenter_tmp)
        deallocate(a)
        ncenter=ncenter_tmp
        allocate(a(ncenter))
        a=a_tmp
        deallocate(a_tmp)
        ntmp=ncenter-ncenter_old
        if (ntmp==0) then
            write(*,*) "No new boundary atoms were added"
        else
            write(*,"(a,i6,a)") " Done!",ntmp," boundary atoms have been added to present system"
        end if
        
    else if (isel==28) then !Axes interconversion
        write(*,"(a)") " Note: Selected two components of atomic fractional coordinates and cell vector lengths will be exchanged"
        write(*,*)
        write(*,*) "0 Return"
        write(*,*) "1 a<-->b interconversion"
        write(*,*) "2 a<-->c interconversion"
        write(*,*) "3 b<-->c interconversion"
        read(*,*) idir
        if (idir==0) cycle
        !Exchange fractional coordinates
        allocate(fcoordall(3,ncenter))
        do iatm=1,ncenter
            rcoord(1)=a(iatm)%x
            rcoord(2)=a(iatm)%y
            rcoord(3)=a(iatm)%z
            call Cart2fract(rcoord,fcoord)
            if (idir==1) then
                tmpval=fcoord(1)
                fcoord(1)=fcoord(2)
                fcoord(2)=tmpval
            else if (idir==2) then
                tmpval=fcoord(1)
                fcoord(1)=fcoord(3)
                fcoord(3)=tmpval
            else if (idir==3) then
                tmpval=fcoord(2)
                fcoord(2)=fcoord(3)
                fcoord(3)=tmpval
            end if
            fcoordall(:,iatm)=fcoord(:)
        end do
        !Exchange cell lengths
        anorm=dsqrt(sum(cellv1**2))
        bnorm=dsqrt(sum(cellv2**2))
        cnorm=dsqrt(sum(cellv3**2))
        if (idir==1) then
            cellv1=cellv1/anorm*bnorm
            cellv2=cellv2/bnorm*anorm
        else if (idir==2) then
            cellv1=cellv1/anorm*cnorm
            cellv3=cellv3/cnorm*anorm
        else if (idir==3) then
            cellv2=cellv2/bnorm*cnorm
            cellv3=cellv3/cnorm*bnorm
        end if
        !Obtain new atomic coordinates
        do iatm=1,ncenter
            call fract2Cart(fcoordall(:,iatm),rcoord)
            a(iatm)%x=rcoord(1)
            a(iatm)%y=rcoord(2)
            a(iatm)%z=rcoord(3)
        end do
        deallocate(fcoordall)
        write(*,*) "Done!"

    else if (isel==29) then !Transform non-orthogonal cell to orthogonal cell
        call cell_trans_driver(1,itransformed)

    else if (isel==30) then !Transform cell by a user-specified transformation matrix
        call cell_trans_driver(2,itransformed)

    else if (isel==31) then !Reduce crystal cell to primitive cell
        call cell_trans_driver(3,itransformed)

    else if (isel==32) then !Cleave surface slab with specified Miller index
        call cell_trans_driver(4,itransformed)

    else if (isel==33) then !Build heterostructure from two periodic structures
        call cell_trans_driver(5,itransformed)
    end if
end do

contains

logical function is_all_atoms(sel,nsel,natm)
implicit none
integer,intent(in) :: nsel,natm,sel(nsel)
integer :: ii,seen(natm)
is_all_atoms=.false.
if (nsel/=natm) return
seen=0
do ii=1,nsel
    if (sel(ii)<1.or.sel(ii)>natm) return
    seen(sel(ii))=seen(sel(ii))+1
end do
if (all(seen==1)) is_all_atoms=.true.
end function

!!--------- Build Cartesian shell transformation matrix Dmat(ncomp,ncomp) under active R in O(3)
! Active coordinate map: r' = R * r, so d = R^T * d'.
! itypes(1:ncomp): Multiwfn Cartesian GTF type indices (1..56) of the same angular momentum L (0..5)
! ifnorm=0: unnormalized polynomial matrix M^(L)(R); ifnorm=1: normalized Cartesian basis matrix D^(L)_cart(R)
subroutine build_cart_rotmat(R,ncomp,itypes,ifnorm,Dmat)
implicit none
real*8,intent(in) :: R(3,3)
integer,intent(in) :: ncomp,itypes(ncomp),ifnorm
real*8,intent(out) :: Dmat(ncomp,ncomp)
real*8,parameter :: dfact_odd(0:5)=(/ 1D0, 1D0, 3D0, 15D0, 105D0, 945D0 /)
real*8 :: poly(0:5,0:5,0:5),pnew(0:5,0:5,0:5),eta(ncomp)
integer :: ii,ip,kk,lx,ly,lz,deg,ia,ib,ic

do ii=1,ncomp
    lx=type2ix(itypes(ii))
    ly=type2iy(itypes(ii))
    lz=type2iz(itypes(ii))
    eta(ii)=1D0/dsqrt(dfact_odd(lx)*dfact_odd(ly)*dfact_odd(lz))
    poly=0D0
    poly(0,0,0)=1D0
    deg=0
    do kk=1,lx
        pnew=0D0
        do ia=0,deg
            do ib=0,deg-ia
                ic=deg-ia-ib
                if (poly(ia,ib,ic)==0D0) cycle
                pnew(ia+1,ib,ic)=pnew(ia+1,ib,ic)+poly(ia,ib,ic)*R(1,1)
                pnew(ia,ib+1,ic)=pnew(ia,ib+1,ic)+poly(ia,ib,ic)*R(2,1)
                pnew(ia,ib,ic+1)=pnew(ia,ib,ic+1)+poly(ia,ib,ic)*R(3,1)
            end do
        end do
        poly=pnew
        deg=deg+1
    end do
    do kk=1,ly
        pnew=0D0
        do ia=0,deg
            do ib=0,deg-ia
                ic=deg-ia-ib
                if (poly(ia,ib,ic)==0D0) cycle
                pnew(ia+1,ib,ic)=pnew(ia+1,ib,ic)+poly(ia,ib,ic)*R(1,2)
                pnew(ia,ib+1,ic)=pnew(ia,ib+1,ic)+poly(ia,ib,ic)*R(2,2)
                pnew(ia,ib,ic+1)=pnew(ia,ib,ic+1)+poly(ia,ib,ic)*R(3,2)
            end do
        end do
        poly=pnew
        deg=deg+1
    end do
    do kk=1,lz
        pnew=0D0
        do ia=0,deg
            do ib=0,deg-ia
                ic=deg-ia-ib
                if (poly(ia,ib,ic)==0D0) cycle
                pnew(ia+1,ib,ic)=pnew(ia+1,ib,ic)+poly(ia,ib,ic)*R(1,3)
                pnew(ia,ib+1,ic)=pnew(ia,ib+1,ic)+poly(ia,ib,ic)*R(2,3)
                pnew(ia,ib,ic+1)=pnew(ia,ib,ic+1)+poly(ia,ib,ic)*R(3,3)
            end do
        end do
        poly=pnew
        deg=deg+1
    end do
    do ip=1,ncomp
        Dmat(ip,ii)=poly(type2ix(itypes(ip)),type2iy(itypes(ip)),type2iz(itypes(ip)))
    end do
end do

if (ifnorm==1) then
    do ii=1,ncomp
        do ip=1,ncomp
            Dmat(ip,ii)=Dmat(ip,ii)*(eta(ii)/eta(ip))
        end do
    end do
end if
end subroutine

!!--------- Build spherical harmonic shell transformation matrix Dsph(2*Lval+1,2*Lval+1) for Lval=2..5
! Matches Multiwfn's exact spherical basis conventions via gensphcartab(1,...): D_sph = T^T * S_cart * D_cart * T
subroutine build_sph_rotmat(R,Lval,Dsph)
implicit none
real*8,intent(in) :: R(3,3)
integer,intent(in) :: Lval
real*8,intent(out) :: Dsph(2*Lval+1,2*Lval+1)
real*8,parameter :: dfact_odd(0:5)=(/ 1D0, 1D0, 3D0, 15D0, 105D0, 945D0 /)
real*8 :: conv5d6d(6,5),conv7f10f(10,7),conv9g15g(15,9),conv11h21h(21,11)
real*8,allocatable :: Tmat(:,:),Dcart(:,:),Scart(:,:),eta(:)
integer,allocatable :: itypes(:)
integer :: nc,ns,ii,jj,sx,sy,sz

nc=(Lval+1)*(Lval+2)/2
ns=2*Lval+1
allocate(Tmat(nc,ns),Dcart(nc,nc),Scart(nc,nc),eta(nc),itypes(nc))
call gensphcartab(1,conv5d6d,conv7f10f,conv9g15g,conv11h21h)
if (Lval==2) then
    itypes=(/ 5,6,7,8,9,10 /)
    Tmat=conv5d6d
else if (Lval==3) then
    itypes=(/ 11,12,13,17,14,15,18,19,16,20 /)
    Tmat=conv7f10f
else if (Lval==4) then
    do ii=1,15
        itypes(ii)=20+ii
    end do
    Tmat=conv9g15g
else if (Lval==5) then
    do ii=1,21
        itypes(ii)=35+ii
    end do
    Tmat=conv11h21h
end if

call build_cart_rotmat(R,nc,itypes,1,Dcart)
do ii=1,nc
    eta(ii)=1D0/dsqrt(dfact_odd(type2ix(itypes(ii)))*dfact_odd(type2iy(itypes(ii)))*dfact_odd(type2iz(itypes(ii))))
end do
Scart=0D0
do ii=1,nc
    do jj=ii,nc
        sx=type2ix(itypes(ii))+type2ix(itypes(jj))
        sy=type2iy(itypes(ii))+type2iy(itypes(jj))
        sz=type2iz(itypes(ii))+type2iz(itypes(jj))
        if (mod(sx,2)==0.and.mod(sy,2)==0.and.mod(sz,2)==0) then
            Scart(ii,jj)=eta(ii)*eta(jj)*dfact_odd(sx/2)*dfact_odd(sy/2)*dfact_odd(sz/2)
            Scart(jj,ii)=Scart(ii,jj)
        end if
    end do
end do
Dsph=matmul(transpose(Tmat),matmul(Scart,matmul(Dcart,Tmat)))
deallocate(Tmat,Dcart,Scart,eta,itypes)
end subroutine

!!--------- Transform wavefunction (CObasa, CObasb, CO, Ptot/Palpha/Pbeta, Sbas) under active orthogonal R in O(3)
! Applies only to non-periodic systems when whole system is transformed; invalidates caches and other matrices.
subroutine transwfn_orth(R,iflag)
implicit none
real*8,intent(in) :: R(3,3)
integer,intent(inout) :: iflag
real*8 :: eye3(3,3),RT(3,3),orthdev
real*8 :: Dsph2(5,5),Dsph3(7,7),Dsph4(9,9),Dsph5(11,11)
real*8 :: Dsh(21,21),Vsh(21,21),Vtmp(21,21)
real*8 :: M1(3,3),M2(6,6),M3(10,10),M4(15,15),M5(21,21),McurT(21,21)
integer,parameter :: lstart(0:5)=(/ 1, 2, 5, 11, 21, 36 /)
integer,parameter :: lnc(0:5)=(/ 1, 3, 6, 10, 15, 21 /)
integer :: ityp_blk(21),slot(21),ccnt(21)
integer :: ii,kk,mm,ip,jp,jat,ish,ipos,i2,nb,isht,ifnorm_car,Lval,nc,maxcopy,icopy,ic
integer :: p1,p2,nincomp,incap,nadd,oldnprims
integer,allocatable :: acnt(:),astart(:),aperm(:),cidx(:,:)
integer,allocatable :: inc_slot(:,:),inc_cen(:),inc_L(:),tmp_slot(:,:),tmp_cen(:),tmp_L(:)
real*8,allocatable :: inc_exp(:),tmp_exp(:),COtmp(:,:),CO_new(:,:)
type(primtype),allocatable :: b_new(:)
logical,allocatable :: visited(:)

if (.not.allocated(b)) return
if (ifPBC>0) then
    write(*,"(a)") " Note: Wavefunction transformation is not supported for periodic systems; only atomic coordinates were updated"
    return
end if

eye3=0D0
eye3(1,1)=1D0; eye3(2,2)=1D0; eye3(3,3)=1D0
orthdev=maxval(abs(matmul(transpose(R),R)-eye3))
if (.not.(orthdev<=1D-6)) then
    write(*,"(a)") " Warning: The applied 3x3 matrix is not orthogonal; wavefunction cannot be transformed and was NOT updated!"
    return
end if
if (any(b(:)%type<1).or.any(b(:)%type>56)) then
    write(*,"(a)") " Warning: Unsupported GTF angular momentum detected; wavefunction was NOT updated!"
    return
end if

if (ifdelvirorb==1) call delvirorb_back(0)

if (allocated(CObasa).and.allocated(shtype).and.allocated(bastype)) then
    if (maxval(abs(shtype))>5) then
        write(*,"(a)") " Warning: Unsupported shell angular momentum (>H) detected; wavefunction was NOT updated!"
        return
    end if
    call build_sph_rotmat(R,2,Dsph2)
    call build_sph_rotmat(R,3,Dsph3)
    call build_sph_rotmat(R,4,Dsph4)
    call build_sph_rotmat(R,5,Dsph5)
    RT=transpose(R)
    ifnorm_car=1
    if (ifiletype==1.and.ifchprog==2) ifnorm_car=0

    !Pass 1: left-multiply CObasa, CObasb, Ptot/Palpha/Pbeta by D_sh, and Sbas by V_sh = D_sh(R^T)^T
    ipos=1
    do ish=1,nshell
        isht=shtype(ish)
        nb=shtype2nbas(isht)
        i2=ipos+nb-1
        if (isht/=0) then
            if (isht>0) then
                call build_cart_rotmat(R,nb,bastype(ipos:i2),ifnorm_car,Dsh(1:nb,1:nb))
                if (allocated(Sbas)) then
                    if (isht==1) then
                        Vsh(1:nb,1:nb)=Dsh(1:nb,1:nb)
                    else
                        call build_cart_rotmat(RT,nb,bastype(ipos:i2),ifnorm_car,Vtmp(1:nb,1:nb))
                        Vsh(1:nb,1:nb)=transpose(Vtmp(1:nb,1:nb))
                    end if
                end if
            else if (isht==-2) then
                Dsh(1:5,1:5)=Dsph2; Vsh(1:5,1:5)=Dsph2
            else if (isht==-3) then
                Dsh(1:7,1:7)=Dsph3; Vsh(1:7,1:7)=Dsph3
            else if (isht==-4) then
                Dsh(1:9,1:9)=Dsph4; Vsh(1:9,1:9)=Dsph4
            else if (isht==-5) then
                Dsh(1:11,1:11)=Dsph5; Vsh(1:11,1:11)=Dsph5
            end if
            CObasa(ipos:i2,:)=matmul(Dsh(1:nb,1:nb),CObasa(ipos:i2,:))
            if (allocated(CObasb)) CObasb(ipos:i2,:)=matmul(Dsh(1:nb,1:nb),CObasb(ipos:i2,:))
            if (allocated(Ptot)) Ptot(ipos:i2,:)=matmul(Dsh(1:nb,1:nb),Ptot(ipos:i2,:))
            if (allocated(Palpha)) Palpha(ipos:i2,:)=matmul(Dsh(1:nb,1:nb),Palpha(ipos:i2,:))
            if (allocated(Pbeta)) Pbeta(ipos:i2,:)=matmul(Dsh(1:nb,1:nb),Pbeta(ipos:i2,:))
            if (allocated(Sbas)) Sbas(ipos:i2,:)=matmul(Vsh(1:nb,1:nb),Sbas(ipos:i2,:))
        end if
        ipos=i2+1
    end do

    !Pass 2: right-multiply Ptot/Palpha/Pbeta by D_sh^T and Sbas by V_sh^T
    if (allocated(Ptot).or.allocated(Palpha).or.allocated(Pbeta).or.allocated(Sbas)) then
        ipos=1
        do ish=1,nshell
            isht=shtype(ish)
            nb=shtype2nbas(isht)
            i2=ipos+nb-1
            if (isht/=0) then
                if (isht>0) then
                    call build_cart_rotmat(R,nb,bastype(ipos:i2),ifnorm_car,Dsh(1:nb,1:nb))
                    if (allocated(Sbas)) then
                        if (isht==1) then
                            Vsh(1:nb,1:nb)=Dsh(1:nb,1:nb)
                        else
                            call build_cart_rotmat(RT,nb,bastype(ipos:i2),ifnorm_car,Vtmp(1:nb,1:nb))
                            Vsh(1:nb,1:nb)=transpose(Vtmp(1:nb,1:nb))
                        end if
                    end if
                else if (isht==-2) then
                    Dsh(1:5,1:5)=Dsph2; Vsh(1:5,1:5)=Dsph2
                else if (isht==-3) then
                    Dsh(1:7,1:7)=Dsph3; Vsh(1:7,1:7)=Dsph3
                else if (isht==-4) then
                    Dsh(1:9,1:9)=Dsph4; Vsh(1:9,1:9)=Dsph4
                else if (isht==-5) then
                    Dsh(1:11,1:11)=Dsph5; Vsh(1:11,1:11)=Dsph5
                end if
                if (allocated(Ptot)) Ptot(:,ipos:i2)=matmul(Ptot(:,ipos:i2),transpose(Dsh(1:nb,1:nb)))
                if (allocated(Palpha)) Palpha(:,ipos:i2)=matmul(Palpha(:,ipos:i2),transpose(Dsh(1:nb,1:nb)))
                if (allocated(Pbeta)) Pbeta(:,ipos:i2)=matmul(Pbeta(:,ipos:i2),transpose(Dsh(1:nb,1:nb)))
                if (allocated(Sbas)) Sbas(:,ipos:i2)=matmul(Sbas(:,ipos:i2),transpose(Vsh(1:nb,1:nb)))
            end if
            ipos=i2+1
        end do
    end if

    !Rebuild primitive GTF coefficient matrix CO from updated CObasa/CObasb
    if (allocated(CObasb)) then
        call CObas2CO(3)
    else
        call CObas2CO(1)
    end if
else
    !Primitive-only wavefunction (.wfn, .wfx, .31): transform CO directly using unnormalized M^(L)(R)
    do Lval=1,5
        nc=lnc(Lval)
        do ic=1,nc
            ityp_blk(ic)=lstart(Lval)+ic-1
        end do
        if (Lval==1) call build_cart_rotmat(R,3,ityp_blk(1:3),0,M1)
        if (Lval==2) call build_cart_rotmat(R,6,ityp_blk(1:6),0,M2)
        if (Lval==3) call build_cart_rotmat(R,10,ityp_blk(1:10),0,M3)
        if (Lval==4) call build_cart_rotmat(R,15,ityp_blk(1:15),0,M4)
        if (Lval==5) call build_cart_rotmat(R,21,ityp_blk(1:21),0,M5)
    end do

    allocate(acnt(ncenter),astart(ncenter+1),aperm(nprims),visited(nprims),COtmp(nmo,21))
    acnt=0
    do kk=1,nprims
        acnt(b(kk)%center)=acnt(b(kk)%center)+1
    end do
    astart(1)=1
    do jat=1,ncenter
        astart(jat+1)=astart(jat)+acnt(jat)
    end do
    acnt=0
    do kk=1,nprims
        jat=b(kk)%center
        aperm(astart(jat)+acnt(jat))=kk
        acnt(jat)=acnt(jat)+1
    end do

    visited=.false.
    nincomp=0
    incap=0
    do jat=1,ncenter
        p1=astart(jat)
        p2=astart(jat+1)-1
        do ip=p1,p2
            kk=aperm(ip)
            if (visited(kk)) cycle
            Lval=type2ix(b(kk)%type)+type2iy(b(kk)%type)+type2iz(b(kk)%type)
            if (Lval==0) then
                visited(kk)=.true.
                cycle
            end if
            nc=lnc(Lval)
            ccnt(1:nc)=0
            do jp=ip,p2
                mm=aperm(jp)
                if (visited(mm)) cycle
                if (type2ix(b(mm)%type)+type2iy(b(mm)%type)+type2iz(b(mm)%type)==Lval) then
                    if (abs(b(mm)%exp-b(kk)%exp)<=1D-10*max(1D0,abs(b(kk)%exp))) then
                        ic=b(mm)%type-lstart(Lval)+1
                        ccnt(ic)=ccnt(ic)+1
                    end if
                end if
            end do
            maxcopy=maxval(ccnt(1:nc))
            allocate(cidx(maxcopy,nc))
            cidx=0
            ccnt(1:nc)=0
            do jp=ip,p2
                mm=aperm(jp)
                if (visited(mm)) cycle
                if (type2ix(b(mm)%type)+type2iy(b(mm)%type)+type2iz(b(mm)%type)==Lval) then
                    if (abs(b(mm)%exp-b(kk)%exp)<=1D-10*max(1D0,abs(b(kk)%exp))) then
                        ic=b(mm)%type-lstart(Lval)+1
                        ccnt(ic)=ccnt(ic)+1
                        cidx(ccnt(ic),ic)=mm
                        visited(mm)=.true.
                    end if
                end if
            end do
            if (Lval==1) McurT(1:3,1:3)=transpose(M1)
            if (Lval==2) McurT(1:6,1:6)=transpose(M2)
            if (Lval==3) McurT(1:10,1:10)=transpose(M3)
            if (Lval==4) McurT(1:15,1:15)=transpose(M4)
            if (Lval==5) McurT(1:21,1:21)=transpose(M5)
            do icopy=1,maxcopy
                slot(1:nc)=cidx(icopy,1:nc)
                if (all(slot(1:nc)>0)) then
                    do ic=1,nc
                        COtmp(:,ic)=CO(:,slot(ic))
                    end do
                    COtmp(:,1:nc)=matmul(COtmp(:,1:nc),McurT(1:nc,1:nc))
                    do ic=1,nc
                        CO(:,slot(ic))=COtmp(:,ic)
                    end do
                else
                    if (nincomp==incap) then
                        if (incap==0) then
                            incap=32
                            allocate(inc_slot(21,incap),inc_cen(incap),inc_L(incap),inc_exp(incap))
                        else
                            allocate(tmp_slot(21,2*incap),tmp_cen(2*incap),tmp_L(2*incap),tmp_exp(2*incap))
                            tmp_slot(:,1:incap)=inc_slot; tmp_cen(1:incap)=inc_cen
                            tmp_L(1:incap)=inc_L; tmp_exp(1:incap)=inc_exp
                            call move_alloc(tmp_slot,inc_slot); call move_alloc(tmp_cen,inc_cen)
                            call move_alloc(tmp_L,inc_L); call move_alloc(tmp_exp,inc_exp)
                            incap=2*incap
                        end if
                    end if
                    nincomp=nincomp+1
                    inc_slot(:,nincomp)=0
                    inc_slot(1:nc,nincomp)=slot(1:nc)
                    inc_cen(nincomp)=jat
                    inc_L(nincomp)=Lval
                    inc_exp(nincomp)=b(kk)%exp
                end if
            end do
            deallocate(cidx)
        end do
    end do

    !Complete any pruned/incomplete Cartesian shells in .wfn/.wfx before transforming them
    if (nincomp>0) then
        nadd=0
        do ii=1,nincomp
            nc=lnc(inc_L(ii))
            do ic=1,nc
                if (inc_slot(ic,ii)==0) nadd=nadd+1
            end do
        end do
        oldnprims=nprims
        allocate(b_new(oldnprims+nadd),CO_new(nmo,oldnprims+nadd))
        b_new(1:oldnprims)=b(1:oldnprims)
        CO_new(:,1:oldnprims)=CO(:,1:oldnprims)
        CO_new(:,oldnprims+1:oldnprims+nadd)=0D0
        kk=oldnprims
        do ii=1,nincomp
            Lval=inc_L(ii)
            nc=lnc(Lval)
            do ic=1,nc
                if (inc_slot(ic,ii)==0) then
                    kk=kk+1
                    b_new(kk)%center=inc_cen(ii)
                    b_new(kk)%type=lstart(Lval)+ic-1
                    b_new(kk)%exp=inc_exp(ii)
                    inc_slot(ic,ii)=kk
                end if
            end do
        end do
        call move_alloc(b_new,b)
        call move_alloc(CO_new,CO)
        nprims=oldnprims+nadd
        do ii=1,nincomp
            Lval=inc_L(ii)
            nc=lnc(Lval)
            if (Lval==1) McurT(1:3,1:3)=transpose(M1)
            if (Lval==2) McurT(1:6,1:6)=transpose(M2)
            if (Lval==3) McurT(1:10,1:10)=transpose(M3)
            if (Lval==4) McurT(1:15,1:15)=transpose(M4)
            if (Lval==5) McurT(1:21,1:21)=transpose(M5)
            do ic=1,nc
                COtmp(:,ic)=CO(:,inc_slot(ic,ii))
            end do
            COtmp(:,1:nc)=matmul(COtmp(:,1:nc),McurT(1:nc,1:nc))
            do ic=1,nc
                CO(:,inc_slot(ic,ii))=COtmp(:,ic)
            end do
        end do
        deallocate(inc_slot,inc_cen,inc_L,inc_exp)
    end if
    deallocate(acnt,astart,aperm,visited,COtmp)
end if

!Invalidate caches and other matrices that were not transformed
if_initlibreta=0
if (nprims_uniq>0) call del_GTFuniq
if (allocated(FmatA)) deallocate(FmatA)
if (allocated(FmatB)) deallocate(FmatB)
if (allocated(Dbas)) deallocate(Dbas)
if (allocated(Quadbas)) deallocate(Quadbas)
if (allocated(Octobas)) deallocate(Octobas)
if (allocated(Hexdebas)) deallocate(Hexdebas)
if (allocated(Tbas)) deallocate(Tbas)
if (allocated(Vbas)) deallocate(Vbas)
if (allocated(Velbas)) deallocate(Velbas)
if (allocated(Magbas)) deallocate(Magbas)
if (allocated(DorbA)) deallocate(DorbA)
if (allocated(DorbB)) deallocate(DorbB)
if (allocated(MagorbA)) deallocate(MagorbA)
if (allocated(MagorbB)) deallocate(MagorbB)
if (allocated(Ptot_prim)) deallocate(Ptot_prim)
if (allocated(Palpha_prim)) deallocate(Palpha_prim)
if (allocated(Pbeta_prim)) deallocate(Pbeta_prim)
if (allocated(Dprim)) deallocate(Dprim)
if (allocated(Quadprim)) deallocate(Quadprim)
if (allocated(Octoprim)) deallocate(Octoprim)
if (allocated(Hexdeprim)) deallocate(Hexdeprim)
if (allocated(CO_pmol)) deallocate(CO_pmol)
if (allocated(MOocc_pmol)) deallocate(MOocc_pmol)
if (allocated(MOene_pmol)) deallocate(MOene_pmol)
if (allocated(MOtype_pmol)) deallocate(MOtype_pmol)
nmo_pmol=0

iflag=1

if (allocated(CObasa)) then
    write(*,"(a)") " Wavefunction has been correspondingly transformed (CObasa/CObasb, CO, Ptot/Palpha/Pbeta, and Sbas updated)"
else
    write(*,"(a)") " Wavefunction has been correspondingly transformed (CO updated)"
end if
write(*,"(a)") " Note: Caches (LIBRETA, unique GTFs, promolecular wavefunction) and other matrices (Fock, multipole, &
&kinetic/potential/velocity/magnetic integrals, primitive density matrices) have been invalidated/cleared"
write(*,"(a)") " Note: ""Restore the original geometry"" (-9) is now disabled"
end subroutine
    
end subroutine



!!---------- Symmetrize current isolated molecular geometry to a chosen point group
! First determines the current point group using a tight tolerance (0.0001 Angstrom),
! then progressively loosens the tolerance up to tol_max to discover any higher-order
! point groups (pre-verified against atom collapse and re-checked at tight tolerance),
! displays them with their RMSD and maximum atomic displacement, and lets the user
! choose which point group to symmetrize the system into.
subroutine symm_geom_to_PG
use defvar
use symmetry
implicit real*8 (a-h,o-z)
integer, parameter :: MAX_CAND = 64
integer, parameter :: NBASE_TOL = 24
real*8, parameter :: base_tols(NBASE_TOL) = (/ &
    0.0002D0, 0.0005D0, 0.0010D0, 0.0020D0, 0.0030D0, 0.0050D0, &
    0.0070D0, 0.0100D0, 0.0150D0, 0.0200D0, 0.0300D0, 0.0400D0, &
    0.0500D0, 0.0700D0, 0.1000D0, 0.1300D0, 0.1600D0, 0.2000D0, &
    0.2500D0, 0.3000D0, 0.3500D0, 0.4000D0, 0.4500D0, 0.5000D0 /)

real*8, allocatable :: coord(:,:), sym_try(:,:), cand_xyz(:,:,:)
integer, allocatable :: atnum(:)
character(len=5) :: cand_pg(MAX_CAND), base_pg
integer :: cand_ord(MAX_CAND), cand_fam(MAX_CAND), cand_rank(MAX_CAND)
real*8 :: cand_tol(MAX_CAND), cand_rmsd(MAX_CAND), cand_maxd(MAX_CAND)
logical :: cand_is_curr(MAX_CAND)
real*8 :: tol_tight, tol_max, tol_k, d_min, d_min_sym, rmsd, maxd, dist
real*8 :: tol_grid(128)
integer :: ntol, itol, ncand, ic, jc, base_ord, base_fam, base_rank
integer :: rk, rk_ver, idx_dup, isel, ierr, i, j, idx_best
type(sym_info_t) :: info_base, info_k, info_ver

if (ncenter <= 0) then
    write(*,*) "Error: No atoms are present in the system!"
    return
end if

if (ncenter == 1) then
    write(*,*) "Current point group: Kh (single atom, no symmetrization is needed)"
    return
end if

allocate(coord(3, ncenter), sym_try(3, ncenter), atnum(ncenter))
allocate(cand_xyz(3, ncenter, MAX_CAND))
do i = 1, ncenter
    atnum(i) = a(i)%index
    coord(1, i) = a(i)%x * b2a
    coord(2, i) = a(i)%y * b2a
    coord(3, i) = a(i)%z * b2a
end do

! Compute minimum pairwise interatomic distance (Angstrom) to guard against atom collapse
d_min = 1.0D30
do i = 1, ncenter - 1
    do j = i + 1, ncenter
        dist = dsqrt((coord(1,i)-coord(1,j))**2 + (coord(2,i)-coord(2,j))**2 + (coord(3,i)-coord(3,j))**2)
        if (dist < d_min) d_min = dist
    end do
end do

tol_tight = 1.0D-4 ! Tight tolerance (Angstrom) for current exact point group
tol_max   = 0.50D0 ! Default upper limit (Angstrom) when loosening tolerance

do while (.true.)
    ! Determine current point group at tight tolerance
    call sym_analyze(ncenter, atnum, coord, tol_tight, info_base, ierr)
    base_pg   = info_base%pg_label
    base_ord  = info_base%group_order
    base_fam  = info_base%pg_family
    base_rank = sym_pg_rank(base_fam, base_ord)

    write(*,*)
    if (base_ord > 0) then
        write(*,"(a,f7.4,a,a,a,i0,a,es9.2,a)") &
            " Current point group (tolerance = ", tol_tight, " Angstrom): ", trim(base_pg), &
            " (order = ", base_ord, ", max deviation = ", info_base%max_sym_err, " Angstrom)"
    else
        write(*,"(a,f7.4,a,a,a,es9.2,a)") &
            " Current point group (tolerance = ", tol_tight, " Angstrom): ", trim(base_pg), &
            " (order = inf, max deviation = ", info_base%max_sym_err, " Angstrom)"
    end if

    ! Build progressive tolerance grid from > tol_tight up to tol_max
    ntol = 0
    do itol = 1, NBASE_TOL
        if (base_tols(itol) > tol_tight .and. base_tols(itol) <= tol_max + 1.0D-12) then
            ntol = ntol + 1
            tol_grid(ntol) = base_tols(itol)
        end if
    end do
    if (ntol == 0) then
        if (tol_max > tol_tight) then
            ntol = 1
            tol_grid(1) = tol_max
        end if
    else
        tol_k = tol_grid(ntol)
        do while (tol_k < tol_max - 1.0D-9 .and. ntol < size(tol_grid))
            tol_k = min(tol_max, tol_k * 1.25D0)
            ntol = ntol + 1
            tol_grid(ntol) = tol_k
        end do
    end if

    ncand = 0
    cand_is_curr = .false.

    ! If current point group is already non-trivial (> C1) and has non-negligible residual,
    ! offer polishing to exact symmetry in the current point group as candidate #1.
    if (base_rank > 1 .and. info_base%max_sym_err > 1.0D-11) then
        call sym_symmetrize_coords(info_base, coord, sym_try)
        call calc_geom_disp(ncenter, coord, sym_try, rmsd, maxd)
        ncand = 1
        cand_pg(1)      = base_pg
        cand_ord(1)     = base_ord
        cand_fam(1)     = base_fam
        cand_rank(1)    = base_rank
        cand_tol(1)     = tol_tight
        cand_rmsd(1)    = rmsd
        cand_maxd(1)    = maxd
        cand_xyz(:,:,1) = sym_try
        cand_is_curr(1) = .true.
    end if

    ! Progressively loosen tolerance to discover verified higher-order point groups
    if (base_fam /= PG_FAM_DINFH .and. base_fam /= PG_FAM_KH) then
        do itol = 1, ntol
            tol_k = tol_grid(itol)
            call sym_analyze(ncenter, atnum, coord, tol_k, info_k, ierr)
            if (ierr /= 0) then
                call sym_free(info_k)
                cycle
            end if
            rk = sym_pg_rank(info_k%pg_family, info_k%group_order)
            if (rk <= base_rank) then
                call sym_free(info_k)
                cycle
            end if

            call sym_symmetrize_coords(info_k, coord, sym_try)

            ! Reject if symmetrization collapses any pair of distinct atoms
            d_min_sym = 1.0D30
            do i = 1, ncenter - 1
                do j = i + 1, ncenter
                    dist = dsqrt((sym_try(1,i)-sym_try(1,j))**2 + &
                                 (sym_try(2,i)-sym_try(2,j))**2 + &
                                 (sym_try(3,i)-sym_try(3,j))**2)
                    if (dist < d_min_sym) d_min_sym = dist
                end do
            end do
            if (d_min > 1.0D-6 .and. d_min_sym < 0.5D0 * d_min) then
                call sym_free(info_k)
                cycle
            end if

            ! Re-verify that symmetrized coordinates genuinely realize at least this point group
            call sym_analyze(ncenter, atnum, sym_try, tol_tight, info_ver, ierr)
            rk_ver = sym_pg_rank(info_ver%pg_family, info_ver%group_order)
            if (ierr /= 0 .or. rk_ver < rk .or. rk_ver <= base_rank) then
                call sym_free(info_ver)
                call sym_free(info_k)
                cycle
            end if

            call calc_geom_disp(ncenter, coord, sym_try, rmsd, maxd)

            ! Deduplicate by verified point-group label; keep lowest RMSD realization
            idx_dup = 0
            do ic = 1, ncand
                if (.not. cand_is_curr(ic) .and. trim(cand_pg(ic)) == trim(info_ver%pg_label)) then
                    idx_dup = ic
                    exit
                end if
            end do

            if (idx_dup > 0) then
                if (rmsd < cand_rmsd(idx_dup) - 1.0D-10) then
                    cand_tol(idx_dup)      = tol_k
                    cand_rmsd(idx_dup)     = rmsd
                    cand_maxd(idx_dup)     = maxd
                    cand_xyz(:,:,idx_dup)  = sym_try
                end if
            else if (ncand < MAX_CAND) then
                ncand = ncand + 1
                cand_pg(ncand)      = info_ver%pg_label
                cand_ord(ncand)     = info_ver%group_order
                cand_fam(ncand)     = info_ver%pg_family
                cand_rank(ncand)    = rk_ver
                cand_tol(ncand)     = tol_k
                cand_rmsd(ncand)    = rmsd
                cand_maxd(ncand)    = maxd
                cand_xyz(:,:,ncand) = sym_try
                cand_is_curr(ncand) = .false.
            end if

            if (info_ver%pg_family == PG_FAM_DINFH .or. info_ver%pg_family == PG_FAM_KH) then
                call sym_free(info_ver)
                call sym_free(info_k)
                exit
            end if
            call sym_free(info_ver)
            call sym_free(info_k)
        end do
    end if
    call sym_free(info_base)

    ! Sort higher-order candidates by ascending rank, then ascending RMSD
    do ic = 1, ncand - 1
        if (cand_is_curr(ic)) cycle
        idx_best = ic
        do jc = ic + 1, ncand
            if (cand_is_curr(jc)) cycle
            if (cand_rank(jc) < cand_rank(idx_best) .or. &
                (cand_rank(jc) == cand_rank(idx_best) .and. cand_rmsd(jc) < cand_rmsd(idx_best))) then
                idx_best = jc
            end if
        end do
        if (idx_best /= ic) call swap_cand(ic, idx_best)
    end do

    ! Display choices to user
    write(*,*)
    if (count(.not. cand_is_curr(1:ncand)) > 0) then
        write(*,"(a,f6.3,a)") " Higher-order point group(s) found by loosening tolerance up to ", tol_max, " Angstrom:"
    else
        write(*,"(a,f6.3,a)") " No higher-order point group was found within tolerance up to ", tol_max, " Angstrom."
    end if
    write(*,"(a,f6.3,a)") " -1: Change maximum search tolerance (current: ", tol_max, " Angstrom)"
    write(*,"(a)")        "  0: Return without modifying geometry"
    do ic = 1, ncand
        if (cand_is_curr(ic)) then
            if (cand_ord(ic) > 0) then
                write(*,"(i3,': ',a5,' (current, polish to exact; order = ',i4,', RMSD = ',f9.5,' A, max disp. = ',f9.5,' A)')") &
                    ic, cand_pg(ic), cand_ord(ic), cand_rmsd(ic), cand_maxd(ic)
            else
                write(*,"(i3,': ',a5,' (current, polish to exact; order =  inf, RMSD = ',f9.5,' A, max disp. = ',f9.5,' A)')") &
                    ic, cand_pg(ic), cand_rmsd(ic), cand_maxd(ic)
            end if
        else
            if (cand_ord(ic) > 0) then
                write(*,"(i3,': ',a5,' (order = ',i4,', tol = ',f7.4,' A, RMSD = ',f9.5,' A, max disp. = ',f9.5,' A)')") &
                    ic, cand_pg(ic), cand_ord(ic), cand_tol(ic), cand_rmsd(ic), cand_maxd(ic)
            else
                write(*,"(i3,': ',a5,' (order =  inf, tol = ',f7.4,' A, RMSD = ',f9.5,' A, max disp. = ',f9.5,' A)')") &
                    ic, cand_pg(ic), cand_tol(ic), cand_rmsd(ic), cand_maxd(ic)
            end if
        end if
    end do

    write(*,*)
    write(*,*) "Input the index of the target point group to symmetrize to:"
    read(*,*) isel

    if (isel == 0) then
        exit
    else if (isel == -1) then
        write(*,*) "Input new maximum search tolerance in Angstrom (e.g. 1.0):"
        read(*,*) tol_k
        if (tol_k > tol_tight) then
            tol_max = tol_k
        else
            write(*,"(a,f7.4,a)") " Error: Maximum tolerance must be larger than ", tol_tight, " Angstrom"
        end if
        cycle
    else if (isel < 1 .or. isel > ncand) then
        write(*,*) "Error: Invalid selection!"
        cycle
    end if

    ! Apply chosen symmetrization directly in current molecular orientation
    sym_try = cand_xyz(:, :, isel)

    ! Update Multiwfn global atomic coordinates (Bohr)
    do i = 1, ncenter
        a(i)%x = sym_try(1, i) / b2a
        a(i)%y = sym_try(2, i) / b2a
        a(i)%z = sym_try(3, i) / b2a
    end do
    if (allocated(connmat)) deallocate(connmat)

    ! Deallocate wavefunction information if loaded, since atomic geometry has changed
    if (allocated(b) .or. allocated(CObasa)) then
        if (loadcharge == -99 .and. nelec > 0.0D0) then
            loadcharge = nint(sum(a(:)%charge) - nelec)
        end if
        call dealloall(2)
        write(*,"(a)") " Note: All wavefunction information has been deallocated because the geometry has been symmetrized"
    end if

    ! Re-verify final geometry at tight tolerance
    call sym_analyze(ncenter, atnum, sym_try, tol_tight, info_ver, ierr)
    write(*,*)
    if (info_ver%group_order > 0) then
        write(*,"(a,a,a,i0,a)") " Done! Geometry has been symmetrized to ", trim(info_ver%pg_label), &
            " (order = ", info_ver%group_order, ")"
    else
        write(*,"(a,a,a)") " Done! Geometry has been symmetrized to ", trim(info_ver%pg_label), " (order = inf)"
    end if
    write(*,"(a,f10.6,a,f10.6,a)") " RMSD = ", cand_rmsd(isel), " Angstrom,  max atomic displacement = ", &
        cand_maxd(isel), " Angstrom"
    write(*,"(a,es10.3,a)") " Verified max symmetry deviation: ", info_ver%max_sym_err, " Angstrom"
    call sym_free(info_ver)
    exit
end do

deallocate(coord, sym_try, atnum, cand_xyz)

contains

integer function sym_pg_rank(fam, g_ord)
    integer, intent(in) :: fam, g_ord
    if (fam == PG_FAM_KH) then
        sym_pg_rank = 1000003
    else if (fam == PG_FAM_DINFH) then
        sym_pg_rank = 1000002
    else if (fam == PG_FAM_CINFV) then
        sym_pg_rank = 1000001
    else
        sym_pg_rank = max(g_ord, 1)
    end if
end function sym_pg_rank

subroutine calc_geom_disp(nat, c1, c2, rmsd_out, maxd_out)
    integer, intent(in) :: nat
    real*8, intent(in)  :: c1(3, nat), c2(3, nat)
    real*8, intent(out) :: rmsd_out, maxd_out
    real*8 :: d2, s2, dm
    integer :: k
    s2 = 0.0D0
    dm = 0.0D0
    do k = 1, nat
        d2 = (c1(1,k)-c2(1,k))**2 + (c1(2,k)-c2(2,k))**2 + (c1(3,k)-c2(3,k))**2
        s2 = s2 + d2
        if (d2 > dm) dm = d2
    end do
    rmsd_out = dsqrt(s2 / dble(nat))
    maxd_out = dsqrt(dm)
end subroutine calc_geom_disp

subroutine swap_cand(i1, i2)
    integer, intent(in) :: i1, i2
    character(len=5) :: t_pg
    integer :: t_i
    real*8 :: t_r
    logical :: t_l
    real*8, allocatable :: t_xyz(:,:)

    t_pg = cand_pg(i1); cand_pg(i1) = cand_pg(i2); cand_pg(i2) = t_pg
    t_i = cand_ord(i1); cand_ord(i1) = cand_ord(i2); cand_ord(i2) = t_i
    t_i = cand_fam(i1); cand_fam(i1) = cand_fam(i2); cand_fam(i2) = t_i
    t_i = cand_rank(i1); cand_rank(i1) = cand_rank(i2); cand_rank(i2) = t_i
    t_r = cand_tol(i1); cand_tol(i1) = cand_tol(i2); cand_tol(i2) = t_r
    t_r = cand_rmsd(i1); cand_rmsd(i1) = cand_rmsd(i2); cand_rmsd(i2) = t_r
    t_r = cand_maxd(i1); cand_maxd(i1) = cand_maxd(i2); cand_maxd(i2) = t_r
    t_l = cand_is_curr(i1); cand_is_curr(i1) = cand_is_curr(i2); cand_is_curr(i2) = t_l
    allocate(t_xyz(3, ncenter))
    t_xyz = cand_xyz(:,:,i1); cand_xyz(:,:,i1) = cand_xyz(:,:,i2); cand_xyz(:,:,i2) = t_xyz
    deallocate(t_xyz)
end subroutine swap_cand

end subroutine symm_geom_to_PG



!!---------- Extract a molecular cluster (central molecule + neighbouring ones)
!The botteneck of cost is call genconnmat(1,0). In fact the cost of this routine can be reduced &
!if directly constructing neighbouring list and then atmfrg
subroutine extract_molclus
use defvar
use util
implicit real*8 (a-h,o-z)
type(atomtype),allocatable :: a_old(:)
character c2000tmp*2000,c80tmp*80
real*8 vec(3)
integer,allocatable :: cenidx(:),atmfrg(:),iffrag(:),idxarr(:)
integer,allocatable :: iext(:) !=1 need to extract, =0 do not need

write(*,"(/,a)") " Input index of an atom, e.g. 5. The whole molecule that the atom belongs to as well as the neighbouring molecules will be extracted"
read(*,*) iselatm
write(*,*) "Input threshold of detecting contact"
write(*,"(a)") " If you input e.g. 1.5, then if the closest distance between a neighbouring molecule &
&and current molecule is shorter than the sum of the corresponding atomic vdW radii multiplied by 1.5, the neighbouring molecule will be extracted"
write(*,*) "If pressing ENTER button directly, 1.2 will be used"
write(*,"(a)") " If you simply want to get the single molecule containing the atom you selected, input 0"
read(*,"(a)") c80tmp
if (c80tmp==" ") then
    crit=1.2D0
else
    read(c80tmp,*) crit
end if

allocate(a_old(ncenter))
a_old=a
ncenter_old=ncenter
deallocate(a)
nelec=0

call walltime(iwalltime1)

write(*,*) "Constructing 5*5*5 supercell..."
!Temporarily replicate original cell in each direction as (-2:2), where 0 is current cell
!This guarantee that we can extract a cluster containing selected molecule and all whole molecules surrounding it
!The original atoms keep their original indices
ncenter=ncenter_old*5*5*5
allocate(a(ncenter))
a(1:ncenter_old)=a_old
icen=ncenter_old
do i1=-2,2
    do i2=-2,2
        do i3=-2,2
            if (i1==0.and.i2==0.and.i3==0) cycle !Original cell
            call tvec_PBC(i1,i2,i3,vec)
            a(icen+1:icen+ncenter_old)=a_old(:)
            a(icen+1:icen+ncenter_old)%x=a_old(:)%x+vec(1)
            a(icen+1:icen+ncenter_old)%y=a_old(:)%y+vec(2)
            a(icen+1:icen+ncenter_old)%z=a_old(:)%z+vec(3)
            icen=icen+ncenter_old
        end do
    end do
end do
deallocate(a_old)

!PBC information is useless anymore
ifPBC=0
cellv1=0
cellv2=0
cellv3=0

write(*,*) "Generating fragments according to connectivity..."
allocate(atmfrg(ncenter))
call genconnfrag(atmfrg) !atmfrg records fragment index of every atom
ncenidx=count(atmfrg==atmfrg(iselatm)) !Number of atoms in central molecule
allocate(iext(ncenter),cenidx(ncenidx))
iext=0
itmp=0
do iatm=1,ncenter
    if (atmfrg(iatm)==atmfrg(iselatm)) then 
        itmp=itmp+1
        cenidx(itmp)=iatm !cenidx array records indices of central atoms
        iext(iatm)=1 !This atom will be extracted
    end if
end do

!Determine which atoms should be kepted
write(*,*) "Determining neighbouring molecules..."
do iatm=1,ncenter
    if (iext(iatm)==1) cycle !This atom is already to be extracted
    vdwr_i=vdwr(a(iatm)%index)
    do idx=1,ncenidx !Cycle atoms in central molecule
        jatm=cenidx(idx)
        sumvdwrad=vdwr_i+vdwr(a(jatm)%index)
        if (atomdist(iatm,jatm,0)<sumvdwrad*crit) then !If an atom is close enough to an atom in central molecule, all atoms having the same fragment index as it will be extracted
            iatmfrg=atmfrg(iatm)
            do katm=1,ncenter
                if (atmfrg(katm)==iatmfrg) iext(katm)=1
            end do
            exit
        end if
    end do
end do

allocate(a_old(ncenter))
a_old=a
ncenter_old=ncenter
ncenter=count(iext==1)
write(*,"(a,i8)") " Done! Number of extracted atoms:",ncenter
deallocate(a)
allocate(a(ncenter))
icen=0
do iatm=1,ncenter_old
    if (iext(iatm)==1) then
        icen=icen+1
        a(icen)=a_old(iatm)
        if (iatm==iselatm) iselnew=icen
    end if
end do

call walltime(iwalltime2)
write(*,"(' Extraction totally took up wall clock time',i10,' s')") iwalltime2-iwalltime1

write(*,"(/,' Index of you previously selected atom in current system:',i8)") iselnew
allocate(iffrag(ncenter),idxarr(ncenter))
call getfragatoms(iselnew,iffrag)
icen=0
do iatm=1,ncenter
    if (iffrag(iatm)==1) then
        icen=icen+1
        idxarr(icen)=iatm
    end if
end do
call arr2str_2(idxarr(1:icen),c2000tmp)
write(*,*) "Atoms in the central molecule:"
write(*,"(a)") trim(c2000tmp)

!Finalize
deallocate(fragatm)
allocate(fragatm(ncenter))
nfragatm=ncenter
forall (i=1:nfragatm) fragatm(i)=i
end subroutine



!!----------- Plot surface distance projection map
subroutine molsurf_distmap
use defvar
use functions
use util
implicit real*8 (a-h,o-z)
real*8 :: rhoiso=0.05D0,zstep=0.05D0/b2a
integer :: isurftype=1
character c80tmp*80,c80tmp2*80

nx=300
ny=300
xlow=minval(a%x)-3
xhigh=maxval(a%x)+3
ylow=minval(a%y)-3
yhigh=maxval(a%y)+3
zstart=maxval(a%z)
zend=minval(a%z)
if (abs(zstart-zend)<0.1D0) zstart=zstart+2/b2a !For molecule in exactly XY plane, zstart is higher than the plane by 2 Angstrom

!Plotting settings
plesel=1 !XY plane
planestpx=1
planestpy=1
planestpz=1
ilenunit2D=2
numdigx=0
numdigy=0
numdigz=1
disshowlabel=2
iatom_on_plane=1 !Show atom label on map
iclrindatmlab=3 !Blue label
iatom_on_plane_far=1
iclrtrans=3
ctrnegstyle=1;ctrnegstyle=0 !Use solid line for negative contour
ngenctr=25
idrawtype=1
idrawcontour=1

if (.not.allocated(a)) then
    write(*,"(a)") " Error: Your input file must contain atom information! Please read Section 2.5 of Multiwfn manual carefully!"
    write(*,*) "Press ENTER button to return"
    read(*,*)
    return
end if

do while(.true.)
    write(*,*)
    call menutitle("Surface distance projection map",10,1)
    write(*,*) "-1 Return"
    write(*,*) " 0 Start calculation"
    if (isurftype==1) write(*,"(a,f9.5,' a.u.')") "  1 Set definition of system surface, current: Promolecular density with isovalue of",rhoiso
    if (isurftype==2) write(*,"(a,f9.5,' a.u.')") "  1 Set definition of system surface, current: Electron density with isovalue of",rhoiso
    if (isurftype==3) write(*,"(a,f7.3)") "  1 Set definition of system surface, current: Superposition of vdW spheres multiplied by",vdwsphscl
    write(*,"(a,f8.3,a,f8.3,a)") "  2 Choose range of X axis, current:",xlow*b2a," to",xhigh*b2a," Angstrom"
    write(*,"(a,f8.3,a,f8.3,a)") "  3 Choose range of Y axis, current:",ylow*b2a," to",yhigh*b2a," Angstrom"
    write(*,"(a,i4)") "  4 Set number of grids in X, current:",nx
    write(*,"(a,i4)") "  5 Set number of grids in Y, current:",ny
    write(*,"(a,f8.4,' Angstrom')") "  6 Set stepsize for detection isosurface in Z, current:",zstep*b2a
    write(*,"(a,f9.4,' Angstrom')") "  7 Set Z position of starting detection, current:",zstart*b2a
    write(*,"(a,f9.4,' Angstrom')") "  8 Set Z position of ending detection, current:",zend*b2a
    write(*,"(a,i5)") "  9 Set number of contour lines to generate, current:",ngenctr
    read(*,*) isel
    
    if (isel==-1) then
        return
    else if (isel==1) then
        write(*,*) "Use which definition of system surface?"
        write(*,*) "1 Promolecular electron density"
        if (allocated(b)) write(*,*) "2 Electron density calculated based on wavefunction"
        write(*,*) "3 Superposition of atomic van der Waals spheres scaled by a factor"
        read(*,*) isurftype
        if (isurftype==1.or.isurftype==2) then
            write(*,*) "Input isovalue of electron density in a.u., e.g. 0.01"
            read(*,*) rhoiso
        else if (isurftype==3) then
            write(*,*) "Input scale factor for vdW radii, e.g. 0.8"
            read(*,*) vdwsphscl
        end if
    else if (isel==2) then
        write(*,*) "Input lower and upper limits of X in Angstrom, e.g. -2.6,8.3"
        read(*,*) xlow,xhigh
        xlow=xlow/b2a
        xhigh=xhigh/b2a
    else if (isel==3) then
        write(*,*) "Input lower and upper limits of Y in Angstrom, e.g. -2.6,8.3"
        read(*,*) ylow,yhigh
        ylow=ylow/b2a
        yhigh=yhigh/b2a
    else if (isel==4) then
        write(*,*) "Input number of grids in X, e.g. 150"
        read(*,*) nx
    else if (isel==5) then
        write(*,*) "Input number of grids in Y, e.g. 150"
        read(*,*) ny
    else if (isel==6) then
        write(*,*) "Input stepsize for detecting isosurface in Z (in Angstrom), e.g. 0.01"
        read(*,*) zstep
        zstep=zstep/b2a
    else if (isel==7) then
        write(*,*) "Input Z position of starting detection (in Angstrom), e.g. 6.25"
        write(*,*) "You can also input e.g. ""a 5"" to use Z coordinate of atom 5 as this position"
        read(*,"(a)") c80tmp
        if (index(c80tmp,'a')/=0) then
            read(c80tmp,*) c80tmp2,iatm
            zstart=a(iatm)%z
        else
            read(c80tmp,*) zstart
            zstart=zstart/b2a
        end if
    else if (isel==8) then
        write(*,*) "Input Z position of ending detection (in Angstrom), e.g. -3.2"
        read(*,*) zend
        zend=zend/b2a
    else if (isel==9) then
        write(*,*) "Number of contour lines to generate, e.g. 30"
        read(*,*) ngenctr
        
    else if (isel==0) then !Start calculation!
        allocate(planemat(nx,ny))
        dx=(xhigh-xlow)/(nx-1)
        dy=(yhigh-ylow)/(ny-1)
        call walltime(iwalltime1)
        call showprog(0,nx)
        planemat=zend-zstart
        ifinish=0
        !$OMP PARALLEL DO SHARED(planemat,ifinish) PRIVATE(ix,iy,xtmp,ytmp,ztmp,tmpval,ifin,tmpvallast,ztmplast) schedule(dynamic) NUM_THREADS(nthreads)
        do ix=1,nx
            xtmp=xlow+dx*(ix-1)
            do iy=1,ny
                ytmp=ylow+dy*(iy-1)
                ztmp=zstart
                do while(ztmp>=zend)
                    if (isurftype==1.or.isurftype==2) then
                        if (isurftype==1) then
                            tmpval=calcprodens(xtmp,ytmp,ztmp,0)
                        else if (isurftype==2) then
                            tmpval=fdens(xtmp,ytmp,ztmp)
                        end if
                        if (tmpval>rhoiso) then
                            if (ztmp==zstart) then
                                planemat(ix,iy)=0
                            else !Use linear interpolation to improve smoothness
                                planemat(ix,iy)=ztmp+(rhoiso-tmpval)/(tmpvallast-tmpval)*zstep - zstart
                            end if
                            exit
                        end if
                        tmpvallast=tmpval
                        ztmplast=ztmp
                    else if (isurftype==3) then
                        call inside_vdWsph(xtmp,ytmp,ztmp,vdwsphscl,ifin)
                        if (ifin==1) then
                            planemat(ix,iy)=ztmp-zstart
                            exit
                        end if
                    end if
                    ztmp=ztmp-zstep
                end do
            end do
            !$OMP CRITICAL
            ifinish=ifinish+1
            call showprog(ifinish,nx)
            !$OMP END CRITICAL
        end do
        !$OMP END PARALLEL DO
        planemat=planemat*b2a
        call walltime(iwalltime2)
        write(*,"(' Calculation took up wall clock time',i10,' s')") iwalltime2-iwalltime1
        
        ngridnum1=nx
        ngridnum2=ny
        orgz2D=zstart
        clrhigh=0
        clrlow=ceiling((zend-zstart)*b2a)-1E-5
        call gencontour(2,clrlow,clrhigh,25) !Generate contour lines evenly covering lower and upper limits
        call planemap_interface("surface projection","distmap",xlow,xhigh,ylow,yhigh,clrlow,clrhigh)
        deallocate(planemat)
    end if
end do
end subroutine

!------- Test if a point is inside molecular vdW surface defined by superposition of Bondi vdW spheres scaled by vdwsphscl
!ifin=1: inside  ifin=0: outside
subroutine inside_vdWsph(xtmp,ytmp,ztmp,vdwsphscl,ifin)
use defvar
implicit real*8 (a-h,o-z)
real*8 xtmp,ytmp,ztmp,vdwsphscl,xyzA(3),xyzB(3)
integer ifin
ifin=0
do iatm=1,ncenter
	rx=a(iatm)%x-xtmp
	ry=a(iatm)%y-ytmp
	rz=a(iatm)%z-ztmp
    if (ifPBC==0) then
    	dist=dsqrt(rx*rx+ry*ry+rz*rz)
    else
        xyzA(1)=xtmp;xyzA(2)=ytmp;xyzA(3)=ztmp
        xyzB(1)=a(iatm)%x;xyzB(2)=a(iatm)%y;xyzB(3)=a(iatm)%z
        call nearest_dist(xyzA,xyzB,dist)
    end if
    if (dist<vdwr(a(iatm)%index)*vdwsphscl) then
        ifin=1
        return
    end if
end do
end subroutine




!!-------- Calculate Fermi-level based on Fermi-Dirac distribution using energies of molecular orbitals
subroutine calc_Fermi_level
use defvar
implicit real*8 (a-h,o-z)
character c80tmp*80
real*8 numelec,numelec_tmp
real*8 :: thres=1D-6

if (allocated(b)) then
    if (wfntype==3.or.wfntype==4) then
        write(*,"(a)") " Note: Because orbital occupation numbers are not all integer, now make orbital occupations integer and satisfy Aufbau principle"
        call make_occ_integer_Aufbau
    end if
    call getHOMOidx
    if (idxHOMO==nmo) then
        write(*,*)
        write(*,*) "Error: This function cannot be used because there is no unoccupied orbitals!"
        return
    end if
else !Load orbital energies from plain text file
    if (allocated(MOene)) deallocate(MOene)
    open(10,file=filename,status="old")
    read(10,"(a)") c80tmp
    read(c80tmp,*,iostat=ierror) nocc,nvir,noccB,nvirB
    if (ierror==0) then !Unrestricted
        wfntype=1
        nelec=nocc+noccB
        nmo=nocc+nvir+noccB+nvirB
        idxHOMO=nocc
        idxHOMOb=nocc+nvir+noccB
    else !Restricted
        read(c80tmp,*) nocc,nvir
        wfntype=0
        nelec=2*nocc
        nmo=nocc+nvir
        idxHOMO=nocc
    end if
    allocate(MOene(nmo))
    read(10,*) MOene(1:nocc)
    read(10,*) MOene(nocc+1:nocc+nvir)
    if (wfntype==1) then
        read(10,*) MOene(nocc+nvir+1:nocc+nvir+noccB)
        read(10,*) MOene(nocc+nvir+noccB+1:nocc+nvir+noccB+nvirB)
    end if
    close(10)
    write(*,*) "Loading orbital energies from input file finished!"
end if

!call nelec_Ef_T(0.14448977718533D0,300D0,numelec)
!write(*,*) numelec

do while(.true.)
    write(*,*)
    write(*,*) "Input temperature (K) for determining Fermi level, e.g. 400"
    write(*,*) "If press ENTER button directly, 298.15 K will be used"
    write(*,*) "Input ""q"" can exit. Input ""thres"" can modify convergence threshold"
    read(*,"(a)") c80tmp
    if (index(c80tmp,'q')/=0) exit
    if (c80tmp==" ") then
        T=298.15D0
    else if (c80tmp=="thres") then
        write(*,*) "Input threshold, e.g. 1E-8"
        read(*,*) thres
        cycle
    else
        read(c80tmp,*) T
    end if
    if (T==0) then
        write(*,"(a)") " Error: Fermi level is ill-defined at 0 K! Any value between E_HOMO and E_LUMO may be acceptable. Press ENTER button to return"
        read(*,*)
        cycle
    end if
    !Use bisection method to determine Fermi level
    if (wfntype==0) then
        vallow=MOene(idxHOMO)
        valhigh=MOene(idxHOMO+1)
    else
        vallow=min(MOene(idxHOMO),MOene(idxHOMOb))
        valhigh=max(MOene(idxHOMO+1),MOene(idxHOMOb+1))
    end if
    if (valhigh==0) then
        write(*,"(a)") " Warning: This file does not contain actually calculated unoccupied orbitals! The result is meaningless!"
        write(*,*) "Press ENTER button to return"
        read(*,*)
        exit
    end if
    iter=0
    write(*,*) "Starting bisection method to determine Fermi level"
    write(*,"(a,f10.1)") " Expected number of electrons:",nelec
    write(*,"(a,1PE10.1)") " Convergence threshold of deviation to expected number of electrons:",thres
    write(*,"(a,2f14.8,a)") " Initial lower and upper limits:",vallow,valhigh," Hartree"
    call nelec_Ef_T(vallow,T,tmp_low)
    call nelec_Ef_T(valhigh,T,tmp_high)
    write(*,"(a,2f18.8)") " Corresponding number of electrons:",tmp_low,tmp_high
    write(*,*)
    do while(.true.)
        iter=iter+1
        Ef=(vallow+valhigh)/2D0
        call nelec_Ef_T(Ef,T,numelec)
        write(*,"(' Iter:',i5,'  Nelec:',f16.8,'  Dev.:',D13.5,'  Ef:',f14.8,' a.u.')") iter,numelec,numelec-nelec,Ef
        if (iter>=1000) then
            write(*,*) "Error: Number of electrons failed to converge to 1E-6 within 1000 iterations!"
            exit
        else if (abs(numelec-nelec)<thres) then
            write(*,"(' Converged! Fermi level is',f14.8,' Hartree',f14.6,' eV')") Ef,Ef*au2eV
            exit
        end if
        if (numelec>nelec) then
            valhigh=Ef
            call nelec_Ef_T(vallow,T,numelec_tmp)
            if (numelec_tmp>nelec) then
                vallow=vallow-0.01D0
                write(*,"(' Decrease lower limit by 0.01 to ',f16.8,' a.u.')") vallow
            end if
        else
            vallow=Ef
            call nelec_Ef_T(valhigh,T,numelec_tmp)
            if (numelec_tmp<nelec) then
                valhigh=valhigh+0.01D0
                write(*,"(' Increase upper limit by 0.01 to ',f16.8,' a.u.')") valhigh
            end if
        end if
    end do
end do
end subroutine
!--------- Get number of electrons at given Fermi level (a.u.) and temperature (K) based on Fermi-Dirac distribution using current orbitals
subroutine nelec_Ef_T(Ef,T,numelec)
use defvar
real*8 occtmp(nmo),Ef,T,numelec
occtmp=0
do imo=1,nmo
    if (MOene(imo)==0) cycle !Skip falsely filled MOs
    !write(*,"(i5,4E16.8)") imo,(MOene(imo)-Ef),(boltzcau*T),(MOene(imo)-Ef)/(boltzcau*T),1D0/( 1+exp( (MOene(imo)-Ef)/(boltzcau*T) ) )
    occtmp(imo)= 1D0/( 1+exp( (MOene(imo)-Ef)/(boltzcau*T) ) )
    !write(*,"(i5,f16.8)") imo,occtmp(imo)
end do
numelec=sum(occtmp)
if (wfntype==0.or.wfntype==2) numelec=numelec*2 !For spatial orbitals, the occupation should be doubled
end subroutine



!!--------- Evaluate Dyson orbital between two single-determinant (DFT/HF) wavefunctions
! For ionization (N -> N-1) or electron attachment (N -> N+1) between two single Slater determinants
! sharing the same nuclear geometry and basis set, the Dyson orbital is evaluated analytically via
! singular value decomposition (SVD) of the occupied MO overlap matrices:
!   phi^D = (prod_k s_k^act) * (prod_k s_k^opp) * (C_H^act * v_{N_H^act})
! where H is the N-electron state and L is the (N-1)-electron state.
subroutine calc_Dyson
use defvar
use util
implicit real*8 (a-h,o-z)
character :: file1_bak*200,filename2*200,spinstr*5,spinch*1
integer :: wfntype1,wfntype2,wfntypeH,ncenter1,nbasis1,nshell1,nprimshell1
integer :: n1a,n1b,n2a,n2b,nHa,nHb,nLa,nLb,ntot1,ntot2,dna,dnb,idir,iactspin
integer :: nH_act,nL_act,nH_opp,nL_opp,ierr,info,imax,isel,nprint
real*8 :: totene1,totene2,toteneH,toteneL,prod_act,prod_opp,smin_act,smin_opp,smin_all
real*8 :: pole_str,cnorm2,maxdev_xyz,maxdev_exp,maxdev_coe,dE_au
integer,allocatable :: atm_idx1(:),shtype1(:),shcen1(:),shcon1(:)
integer,allocatable :: idx1a(:),idx1b(:),idx2a(:),idx2b(:),idxH_act(:),sortidx(:)
real*8,allocatable :: atm_xyz1(:,:),primshexp1(:),primshcoeff1(:)
real*8,allocatable :: Ca1(:,:),Cb1(:,:),Ca2(:,:),Cb2(:,:)
real*8,allocatable :: CH_act(:,:),CL_act(:,:),CH_opp(:,:),CL_opp(:,:)
real*8,allocatable :: S_act(:,:),U_act(:,:),V_act(:,:),sing_act(:)
real*8,allocatable :: S_opp(:,:),U_opp(:,:),V_opp(:,:),sing_opp(:)
real*8,allocatable :: v_dyson(:),c_dyson(:),contri_pct(:)

write(*,*)
call menutitle("Dyson orbital analysis",15,2)

! Validate State 1 (currently loaded wavefunction)
if (.not.allocated(CObasa)) then
    write(*,"(a)") " Error: The loaded file does not contain basis function information (e.g., .fch, .molden, .mwfn)!"
    return
end if
if (ifPBC>0) then
    write(*,"(a)") " Error: Periodic boundary condition (PBC) wavefunction is not supported!"
    return
end if
if (wfntype/=0.and.wfntype/=1.and.wfntype/=2) then
    write(*,"(a)") " Error: Only single-determinant wavefunctions (R/U/RO DFT or HF) are supported! &
    &Post-HF/MCSCF natural orbital wavefunctions cannot be used to construct Dyson orbitals."
    return
end if

call extract_occ_mo_dyson(Ca1,Cb1,idx1a,idx1b,n1a,n1b,ierr)
if (ierr/=0) then
    write(*,"(a)") " Error: Fractional or invalid orbital occupations detected in State 1! &
    &Only integer-occupied single-determinant wavefunctions are supported."
    return
end if

! Save State 1 metadata and geometry/basis definitions
file1_bak=trim(filename)
wfntype1=wfntype
ncenter1=ncenter
nbasis1=nbasis
nshell1=nshell
nprimshell1=nprimshell
totene1=totenergy
allocate(atm_idx1(ncenter1),atm_xyz1(3,ncenter1))
atm_idx1(:)=a(:)%index
atm_xyz1(1,:)=a(:)%x
atm_xyz1(2,:)=a(:)%y
atm_xyz1(3,:)=a(:)%z
allocate(shtype1(nshell1),shcen1(nshell1),shcon1(nshell1))
shtype1(:)=shtype(:)
shcen1(:)=shcen(:)
shcon1(:)=shcon(:)
allocate(primshexp1(nprimshell1),primshcoeff1(nprimshell1))
primshexp1(:)=primshexp(:)
primshcoeff1(:)=primshcoeff(:)

write(*,"(a,i5,a,i5,a,i5)") " State 1 (loaded): N_alpha =",n1a,",  N_beta =",n1b,",  N_total =",n1a+n1b
write(*,"(a)") " Input path of State 2 (N-1 or N+1 state) wavefunction file. e.g. D:\Palaio\Faliro\N-1.mwfn"
write(*,*) "Input 0 can return"
write(*,"(a)") " Note: State 2 must have identical geometry & basis set and differ by 1 electron"
do while(.true.)
    read(*,"(a)") filename2
    call remove_quotemark(filename2)
    filename2=adjustl(filename2)
    if (trim(filename2)=="0") return
    inquire(file=trim(filename2),exist=alive)
    if (alive) exit
    write(*,*) "Cannot find the file, input again (or input 0 to return):"
end do

! Load State 2
write(*,"(a)") " Loading State 2: "//trim(filename2)
call dealloall(0)
call readinfile(trim(filename2),1)

! Validate State 2
if (.not.allocated(CObasa)) then
    write(*,"(a)") " Error: State 2 file does not contain basis function information!"
    goto 900
end if
if (ifPBC>0) then
    write(*,"(a)") " Error: Periodic boundary condition (PBC) wavefunction is not supported!"
    goto 900
end if
if (wfntype/=0.and.wfntype/=1.and.wfntype/=2) then
    write(*,"(a)") " Error: State 2 must be a single-determinant wavefunction (R/U/RO DFT or HF)!"
    goto 900
end if

! Verify identical geometry and basis set
if (ncenter/=ncenter1) then
    write(*,"(a)") " Error: Number of atoms differs between State 1 and State 2!"
    goto 900
end if
if (any(a(:)%index/=atm_idx1(:))) then
    write(*,"(a)") " Error: Atom types or ordering differ between State 1 and State 2!"
    goto 900
end if
maxdev_xyz=max(maxval(abs(a(:)%x-atm_xyz1(1,:))),maxval(abs(a(:)%y-atm_xyz1(2,:))),maxval(abs(a(:)%z-atm_xyz1(3,:))))
if (maxdev_xyz>1D-3) then
    write(*,"(a,f12.6,a)") " Error: Nuclear geometries differ (max deviation =",maxdev_xyz," Bohr)!"
    write(*,"(a)") " Dyson orbitals require identical nuclear geometry (Born-Oppenheimer vertical transition)."
    goto 900
end if
if (nbasis/=nbasis1.or.nshell/=nshell1.or.nprimshell/=nprimshell1) then
    write(*,"(a)") " Error: Basis set dimensions differ between State 1 and State 2!"
    goto 900
end if
maxdev_exp=maxval(abs(primshexp(:)-primshexp1(:)))
maxdev_coe=maxval(abs(primshcoeff(:)-primshcoeff1(:)))
if (any(shtype(:)/=shtype1(:)).or.any(shcen(:)/=shcen1(:)).or.any(shcon(:)/=shcon1(:)) &
    .or.maxdev_exp>1D-5.or.maxdev_coe>1D-5) then
    write(*,"(a)") " Error: Basis set definitions or shell ordering differ between State 1 and State 2!"
    goto 900
end if

call extract_occ_mo_dyson(Ca2,Cb2,idx2a,idx2b,n2a,n2b,ierr)
if (ierr/=0) then
    write(*,"(a)") " Error: Fractional or invalid orbital occupations detected in State 2!"
    goto 900
end if
wfntype2=wfntype
totene2=totenergy

! Verify electron count difference == 1 and determine H (N-electron) vs L ((N-1)-electron) state
ntot1=n1a+n1b
ntot2=n2a+n2b
if (abs(ntot1-ntot2)/=1) then
    write(*,"(a,i5,a,i5)") " Error: The two states must differ by exactly 1 electron! Found N1 =",ntot1,", N2 =",ntot2
    goto 900
end if

if (ntot1==ntot2+1) then
    idir=1 ! State 1 -> State 2: ionization (N -> N-1)
    nHa=n1a; nHb=n1b; nLa=n2a; nLb=n2b
    wfntypeH=wfntype1
    toteneH=totene1; toteneL=totene2
else
    idir=2 ! State 1 -> State 2: attachment (N -> N+1)
    nHa=n2a; nHb=n2b; nLa=n1a; nLb=n1b
    wfntypeH=wfntype2
    toteneH=totene2; toteneL=totene1
end if

dna=nHa-nLa
dnb=nHb-nLb
if (dna==1.and.dnb==0) then
    iactspin=1
    spinstr="Alpha"
    spinch="A"
    nH_act=nHa; nL_act=nLa
    nH_opp=nHb; nL_opp=nLb
else if (dna==0.and.dnb==1) then
    iactspin=2
    spinstr="Beta"
    spinch="B"
    nH_act=nHb; nL_act=nLb
    nH_opp=nHa; nL_opp=nLa
else
    write(*,"(a,i4,a,i4,a)") " Error: Spin occupations are incompatible with a one-electron transition (dNa =", &
        dna,", dNb =",dnb,")!"
    write(*,"(a)") " For a non-zero Dyson orbital, (dNa, dNb) between the N and N-1 states must be (1, 0) or (0, 1)."
    goto 900
end if

if (.not.allocated(Sbas)) call genSbas_curr

! Assign active-spin and opposite-spin occupied MO blocks
allocate(CH_act(nbasis,nH_act),CL_act(nbasis,nL_act),idxH_act(nH_act))
allocate(CH_opp(nbasis,nH_opp),CL_opp(nbasis,nL_opp))
if (idir==1) then
    if (iactspin==1) then
        CH_act=Ca1; CL_act=Ca2; idxH_act=idx1a
        CH_opp=Cb1; CL_opp=Cb2
    else
        CH_act=Cb1; CL_act=Cb2; idxH_act=idx1b
        CH_opp=Ca1; CL_opp=Ca2
    end if
else
    if (iactspin==1) then
        CH_act=Ca2; CL_act=Ca1; idxH_act=idx2a
        CH_opp=Cb2; CL_opp=Cb1
    else
        CH_act=Cb2; CL_act=Cb1; idxH_act=idx2b
        CH_opp=Ca2; CL_opp=Ca1
    end if
end if

! Active-spin overlap matrix S_act = (CL_act)^T * Sbas * CH_act (dimension nL_act x nH_act)
allocate(v_dyson(nH_act),c_dyson(nbasis))
if (nL_act==0) then
    prod_act=1D0
    smin_act=1D0
    v_dyson(1)=1D0
else
    allocate(S_act(nL_act,nH_act),U_act(nL_act,nL_act),V_act(nH_act,nH_act),sing_act(nL_act))
    S_act=matmul(transpose(CL_act),matmul(Sbas,CH_act))
    call SVDmat(1,S_act,U_act,V_act,sing_act,info)
    if (info/=0) then
        write(*,"(a,i6)") " Error: SVD failed for active-spin overlap matrix, info =",info
        goto 900
    end if
    v_dyson(:)=V_act(:,nH_act)
    prod_act=product(sing_act(1:nL_act))
    smin_act=minval(sing_act(1:nL_act))
end if

! Opposite-spin overlap matrix S_opp = (CL_opp)^T * Sbas * CH_opp (dimension nL_opp x nH_opp)
if (nL_opp==0) then
    prod_opp=1D0
    smin_opp=1D0
else
    allocate(S_opp(nL_opp,nH_opp),U_opp(nL_opp,nL_opp),V_opp(nH_opp,nH_opp),sing_opp(nL_opp))
    S_opp=matmul(transpose(CL_opp),matmul(Sbas,CH_opp))
    call SVDmat(1,S_opp,U_opp,V_opp,sing_opp,info)
    if (info/=0) then
        write(*,"(a,i6)") " Error: SVD failed for opposite-spin overlap matrix, info =",info
        goto 900
    end if
    prod_opp=product(sing_opp(1:nL_opp))
    smin_opp=minval(sing_opp(1:nL_opp))
end if

! Fix sign convention so the dominant canonical MO contribution is positive
imax=maxloc(abs(v_dyson),1)
if (v_dyson(imax)<0D0) v_dyson=-v_dyson

! Construct normalized Dyson orbital in AO basis
c_dyson=matmul(CH_act,v_dyson)
cnorm2=dot_product(c_dyson,matmul(Sbas,c_dyson))
if (cnorm2>1D-12) c_dyson=c_dyson/dsqrt(cnorm2)

pole_str=(prod_act*prod_opp)**2
smin_all=min(smin_act,smin_opp)

! Print summary
write(*,*)
write(*,"(a,i5,a,i5,a,i5)") " State 1: N_alpha =",n1a,",  N_beta =",n1b,",  N_total =",ntot1
write(*,"(a,i5,a,i5,a,i5)") " State 2: N_alpha =",n2a,",  N_beta =",n2b,",  N_total =",ntot2
if (idir==1) then
    write(*,"(a)") " Transition (State 1 -> State 2): Electron ionization (N -> N-1)"
else
    write(*,"(a)") " Transition (State 1 -> State 2): Electron attachment (N -> N+1)"
end if
write(*,"(a,a)") " Active spin of Dyson orbital: ",trim(spinstr)
if (totene1/=0D0.and.totene2/=0D0) then
    dE_au=toteneL-toteneH
    if (idir==1) then
        write(*,"(a,f12.6,a,f10.4,a)") " Vertical ionization energy E(N-1)-E(N):",dE_au," Hartree (",dE_au*au2eV," eV)"
    else
        write(*,"(a,f12.6,a,f10.4,a)") " Vertical electron affinity E(N)-E(N+1):",dE_au," Hartree (",dE_au*au2eV," eV)"
    end if
end if
write(*,"(a,f12.6,a,f10.6,a)") " Active-spin remaining-orbital overlap product:   ",prod_act, &
    "  (min orbital overlap:",smin_act,")"
write(*,"(a,f12.6,a,f10.6,a)") " Opposite-spin remaining-orbital overlap product: ",prod_opp, &
    "  (min orbital overlap:",smin_opp,")"
write(*,"(a,f12.6)") " Pole strength (spectroscopic factor) ||phi^D||^2:",pole_str

if (smin_all<1D-2.or.pole_str<1D-4) then
    write(*,*)
    write(*,"(a)") " Warning: At least one remaining-orbital overlap is nearly zero (||phi^D||^2 ~ 0)! &
    &The two determinants are nearly orthogonal (e.g., multi-electron rearrangement or symmetry-forbidden transition), &
    &so the Dyson orbital effectively vanishes and its spatial shape is not uniquely defined."
else if (smin_all<0.8D0) then
    write(*,*)
    write(*,"(a,f8.4,a)") " Note: Significant relaxation of remaining orbitals detected (min orbital overlap =", &
        smin_all,")."
end if

! Print MO composition of normalized Dyson orbital in occupied MOs of the N-electron state
allocate(contri_pct(nH_act),sortidx(nH_act))
do i=1,nH_act
    contri_pct(i)=v_dyson(i)**2*100D0
    sortidx(i)=i
end do
call sortr8(contri_pct,list=sortidx)
write(*,*)
if (idir==1) then
    write(*,"(a)") " Composition of normalized Dyson orbital in occupied MOs of State 1 (N-electron state):"
else
    write(*,"(a)") " Composition of normalized Dyson orbital in occupied MOs of State 2 (N-electron state):"
end if
nprint=0
do i=nH_act,1,-1
    j=sortidx(i)
    if (contri_pct(i)<0.001D0.and.nprint>=1) exit
    if (contri_pct(i)<0.1D0.and.nprint>=5) exit
    nprint=nprint+1
    if (wfntypeH==1) then
        write(*,"('   MO',i6,a,' :  coeff =',f11.6,'   contribution =',f8.3,'%')") idxH_act(j),spinch,v_dyson(j),contri_pct(i)
    else
        write(*,"('   MO',i6,'  :  coeff =',f11.6,'   contribution =',f8.3,'%')") idxH_act(j),v_dyson(j),contri_pct(i)
    end if
end do

! Store the Dyson orbital in global Multiwfn wavefunction arrays (wfntype=3, orbital 1 = normalized Dyson orbital, occ = pole_str)
wfntype=3
nmo=nbasis
nindbasis=1
naelec=pole_str/2D0
nbelec=pole_str/2D0
nelec=pole_str
totenergy=0D0
virialratio=0D0
if (allocated(CObasa)) deallocate(CObasa)
if (allocated(CObasb)) deallocate(CObasb)
if (allocated(MOocc)) deallocate(MOocc)
if (allocated(MOene)) deallocate(MOene)
if (allocated(MOtype)) deallocate(MOtype)
allocate(CObasa(nbasis,nbasis),MOocc(nmo),MOene(nmo),MOtype(nmo))
CObasa=0D0
CObasa(:,1)=c_dyson(:)
MOocc=0D0
MOocc(1)=pole_str
MOene=0D0
MOtype=0
if (allocated(MOsym)) then
    deallocate(MOsym)
    allocate(MOsym(nmo))
    MOsym="?"
end if
call genP

! Post-processing menu
do while(.true.)
    write(*,*)
    write(*,*) "0 Return and reload initial wavefunction"
    write(*,*) "1 Export Dyson orbital to Dyson.mwfn and then load it for subsequent analysis"
    write(*,*) "2 Export Dyson orbital to Dyson.mwfn"
    read(*,*) isel
    if (isel==0) then
        exit
    else if (isel==1) then
        call outmwfn("Dyson.mwfn",10,0)
        call dealloall(0)
        call readinfile("Dyson.mwfn",1)
        filename="Dyson.mwfn"
        write(*,*)
        write(*,"(a)") " Dyson.mwfn has been exported and loaded into Multiwfn!"
        write(*,"(a)") " Orbital 1 is the unit-normalized Dyson orbital with occupation = pole strength ||phi^D||^2. &
        &Visualizing/analyzing orbital 1 gives phi^D_norm(r), while electron density gives |phi^D(r)|^2"
        return
    else if (isel==2) then
        call outmwfn("Dyson.mwfn",10,0)
        write(*,"(a)") " Exported to Dyson.mwfn in current folder (orbital 1 = normalized Dyson orbital, occ = ||phi^D||^2)"
    end if
end do

900 continue
write(*,*)
write(*,"(a)") " Reloading "//trim(file1_bak)//" to recover initial status..."
call dealloall(0)
call readinfile(trim(file1_bak),1)
filename=trim(file1_bak)

contains

subroutine extract_occ_mo_dyson(Ca_out,Cb_out,idxa_out,idxb_out,na_out,nb_out,istat)
real*8,allocatable,intent(out) :: Ca_out(:,:),Cb_out(:,:)
integer,allocatable,intent(out) :: idxa_out(:),idxb_out(:)
integer,intent(out) :: na_out,nb_out,istat
integer :: imo,iocc,ia,ib

istat=0
na_out=0
nb_out=0
if (wfntype==0.or.wfntype==2) then
    do imo=1,nbasis
        if (abs(MOocc(imo)-nint(MOocc(imo)))>1D-3) then
            istat=1
            return
        end if
        iocc=nint(MOocc(imo))
        if (iocc==2) then
            na_out=na_out+1
            nb_out=nb_out+1
        else if (iocc==1) then
            if (MOtype(imo)==2) then
                nb_out=nb_out+1
            else
                na_out=na_out+1
            end if
        else if (iocc/=0) then
            istat=1
            return
        end if
    end do
    allocate(Ca_out(nbasis,na_out),Cb_out(nbasis,nb_out),idxa_out(na_out),idxb_out(nb_out))
    ia=0; ib=0
    do imo=1,nbasis
        iocc=nint(MOocc(imo))
        if (iocc==2) then
            ia=ia+1; Ca_out(:,ia)=CObasa(:,imo); idxa_out(ia)=imo
            ib=ib+1; Cb_out(:,ib)=CObasa(:,imo); idxb_out(ib)=imo
        else if (iocc==1) then
            if (MOtype(imo)==2) then
                ib=ib+1; Cb_out(:,ib)=CObasa(:,imo); idxb_out(ib)=imo
            else
                ia=ia+1; Ca_out(:,ia)=CObasa(:,imo); idxa_out(ia)=imo
            end if
        end if
    end do
else if (wfntype==1) then
    do imo=1,nbasis
        if (abs(MOocc(imo)-nint(MOocc(imo)))>1D-3) then
            istat=1
            return
        end if
        iocc=nint(MOocc(imo))
        if (iocc==1) then
            na_out=na_out+1
        else if (iocc/=0) then
            istat=1
            return
        end if
    end do
    do imo=1,nbasis
        if (abs(MOocc(nbasis+imo)-nint(MOocc(nbasis+imo)))>1D-3) then
            istat=1
            return
        end if
        iocc=nint(MOocc(nbasis+imo))
        if (iocc==1) then
            nb_out=nb_out+1
        else if (iocc/=0) then
            istat=1
            return
        end if
    end do
    allocate(Ca_out(nbasis,na_out),Cb_out(nbasis,nb_out),idxa_out(na_out),idxb_out(nb_out))
    ia=0
    do imo=1,nbasis
        if (nint(MOocc(imo))==1) then
            ia=ia+1; Ca_out(:,ia)=CObasa(:,imo); idxa_out(ia)=imo
        end if
    end do
    ib=0
    do imo=1,nbasis
        if (nint(MOocc(nbasis+imo))==1) then
            ib=ib+1; Cb_out(:,ib)=CObasb(:,imo); idxb_out(ib)=imo
        end if
    end do
else
    istat=1
end if
end subroutine extract_occ_mo_dyson

end subroutine calc_Dyson



!!--------- Calculate charge transfer integral (electronic coupling) via POD2L or DIPRO
! Supports Nfrag >= 2 fragments, closed-shell (wfntype=0) and unrestricted open-shell (wfntype=1),
! linear dependency (nindbasis < nbasis), automatic degenerate-subspace block Lowdin orthogonalization,
! both noCP and CP monomer wavefunctions for DIPRO, and exporting POD2L diabatic orbitals to .mwfn
subroutine calc_transfer_integral
use defvar
use util
implicit real*8 (a-h,o-z)

type :: t_dim_spin
    real*8,allocatable :: T(:,:),E(:),occ(:) ! T = S * C_D (nbasis_D x nmo_eff_D)
end type t_dim_spin

type :: t_spin_ti
    integer :: norb=0,idxH=0,idxL=0
    real*8,allocatable :: ene(:),iso(:),occ(:),norm(:),gam(:,:),cloc(:,:)
end type t_spin_ti

type :: t_frag_ti
    integer :: natm=0,nbas=0,wfntype=0
    integer,allocatable :: atm(:),bas(:)
    character(len=200) :: fname=" "
    type(t_spin_ti) :: s(2)
end type t_frag_ti

real*8,parameter :: deg_thr_eV=0.05D0
real*8 :: deg_thr_au,au2meV
character(len=200) :: fileD_bak,c200tmp
character(len=2000) :: c2000tmp
integer :: nfrag,imethod,nspin,nspin_D,nmo_eff_D,ncenter_D,nbasis_D,nshell_D,nprimshell_D,wfntype_D
integer :: nconn,ifrag,iatm,ibas,ish,isel,ierr,nshow,i1,i2,nrem,itmp,idx,ntmp
integer,allocatable :: atmfrg(:),assigned(:),tmpidx(:),idxlist1(:)
integer,allocatable :: atm_idx_D(:),bascen_D(:),bastype_D(:),shtype_D(:),shcen_D(:),shcon_D(:),shprim0_D(:)
real*8,allocatable :: atm_xyz_D(:,:),primshexp_D(:),primshcoeff_D(:),Sbas_D(:,:)
type(t_dim_spin) :: dim_s(2)
type(t_frag_ti),allocatable :: frag(:)

au2meV=au2eV*1000D0
deg_thr_au=deg_thr_eV/au2eV

write(*,*)
call menutitle("Charge transfer integral (electronic coupling)",12,2)

! Validate loaded whole-system wavefunction
if (.not.allocated(CObasa)) then
    write(*,"(a)") " Error: Loaded file lacks basis function info (.fch/.molden/.mwfn required)!"
    return
end if
if (ifPBC>0) then
    write(*,"(a)") " Error: Periodic boundary condition (PBC) wavefunction is not supported!"
    return
end if
if (wfntype/=0.and.wfntype/=1) then
    write(*,"(a)") " Error: Only single-determinant RHF/RKS and UHF/UKS wavefunctions supported!"
    return
end if
nmo_eff_D=get_nmo_eff()
if (nmo_eff_D<=0.or.all(MOene(1:nmo_eff_D)==0D0)) then
    write(*,"(a)") " Error: Canonical molecular orbitals with non-zero energies are required!"
    return
end if
if (nmo_eff_D<nbasis) then
    write(*,"(a,i0,a,i0,a)") " Note: Linear dependency (",nmo_eff_D," active MOs / ",nbasis," basis funcs)."
end if
if (.not.allocated(Sbas)) call genSbas_curr

! Snapshot whole-system data so DIPRO monomer loads never disturb complex matrices
fileD_bak=trim(filename)
ncenter_D=ncenter; nbasis_D=nbasis; nshell_D=nshell; nprimshell_D=nprimshell; wfntype_D=wfntype
nspin_D=1; if (wfntype_D==1) nspin_D=2

allocate(atm_idx_D(ncenter_D),atm_xyz_D(3,ncenter_D),bascen_D(nbasis_D),bastype_D(nbasis_D))
atm_idx_D=a(:)%index
atm_xyz_D(1,:)=a(:)%x; atm_xyz_D(2,:)=a(:)%y; atm_xyz_D(3,:)=a(:)%z
bascen_D=bascen(1:nbasis_D); bastype_D=bastype(1:nbasis_D)

allocate(shtype_D(nshell_D),shcen_D(nshell_D),shcon_D(nshell_D),shprim0_D(nshell_D))
shtype_D=shtype(1:nshell_D); shcen_D=shcen(1:nshell_D); shcon_D=shcon(1:nshell_D)
itmp=1
do ish=1,nshell_D
    shprim0_D(ish)=itmp; itmp=itmp+shcon_D(ish)
end do
allocate(primshexp_D(nprimshell_D),primshcoeff_D(nprimshell_D),Sbas_D(nbasis_D,nbasis_D))
primshexp_D=primshexp(1:nprimshell_D); primshcoeff_D=primshcoeff(1:nprimshell_D)
Sbas_D=Sbas(1:nbasis_D,1:nbasis_D)

do i1=1,nspin_D
    allocate(dim_s(i1)%T(nbasis_D,nmo_eff_D),dim_s(i1)%E(nmo_eff_D),dim_s(i1)%occ(nmo_eff_D))
    if (i1==1) then
        call dgemm('N','N',nbasis_D,nmo_eff_D,nbasis_D,1D0,Sbas_D,nbasis_D,CObasa,nbasis_D,0D0,dim_s(1)%T,nbasis_D)
        dim_s(1)%E=MOene(1:nmo_eff_D); dim_s(1)%occ=MOocc(1:nmo_eff_D)
    else
        call dgemm('N','N',nbasis_D,nmo_eff_D,nbasis_D,1D0,Sbas_D,nbasis_D,CObasb,nbasis_D,0D0,dim_s(2)%T,nbasis_D)
        dim_s(2)%E=MOene(nbasis_D+1:nbasis_D+nmo_eff_D); dim_s(2)%occ=MOocc(nbasis_D+1:nbasis_D+nmo_eff_D)
    end if
end do

! ===== Step 1: Define fragments (initial stage only) =====
allocate(atmfrg(ncenter_D),tmpidx(ncenter_D))
call genconnfrag(atmfrg)
nconn=maxval(atmfrg)
write(*,"(/,a,i5,a)") " Detected",nconn," covalently connected molecular fragment(s):"
nshow=min(nconn,20)
do ifrag=1,nshow
    ntmp=0
    do iatm=1,ncenter_D
        if (atmfrg(iatm)==ifrag) then; ntmp=ntmp+1; tmpidx(ntmp)=iatm; end if
    end do
    call arr2str_2(tmpidx(1:ntmp),c2000tmp)
    write(*,"('   Molecule',i4,' (',i5,' atoms): ',a)") ifrag,ntmp,trim(c2000tmp)
end do
if (nconn>nshow) write(*,"('   ... (',i5,' more fragments omitted)')") nconn-nshow

write(*,*)
do while(.true.)
    if (nconn>=2) then
        write(*,"(a,i0,a)") " Input # of fragments (>=2), ENTER to use all ",nconn," detected (0 to return):"
    else
        write(*,"(a)") " Input number of fragments to define (>=2, or 0 to return), e.g. 2:"
    end if
    read(*,"(a)") c200tmp; c200tmp=adjustl(c200tmp)
    if (len_trim(c200tmp)==0) then
        if (nconn<2) then
            write(*,"(a)") " Error: Only 1 molecule detected; please input number of fragments >= 2."
            cycle
        end if
        nfrag=nconn
        allocate(frag(nfrag))
        do ifrag=1,nfrag
            ntmp=count(atmfrg==ifrag); frag(ifrag)%natm=ntmp
            allocate(frag(ifrag)%atm(ntmp))
            itmp=0
            do iatm=1,ncenter_D
                if (atmfrg(iatm)==ifrag) then; itmp=itmp+1; frag(ifrag)%atm(itmp)=iatm; end if
            end do
        end do
        exit
    end if
    read(c200tmp,*,iostat=ierr) nfrag
    if (ierr/=0.or.nfrag<0.or.nfrag==1.or.nfrag>ncenter_D) then
        write(*,*) "Error: Invalid number of fragments, please input again."
        cycle
    end if
    if (nfrag==0) return
    allocate(frag(nfrag),assigned(ncenter_D))
    assigned=0
    do ifrag=1,nfrag
        nrem=count(assigned==0)
        do while(.true.)
            if (ifrag==nfrag.and.nrem>0) then
                write(*,"(/,a,i0,a)") " Input atoms of fragment ",ifrag," (e.g. 13-24; ENTER for remaining):"
            else
                write(*,"(/,a,i0,a)") " Input atoms of fragment ",ifrag," (e.g. 1-12 or 1,3-6,8):"
            end if
            read(*,"(a)") c2000tmp; c2000tmp=adjustl(c2000tmp)
            if (len_trim(c2000tmp)==0) then
                if (ifrag==nfrag.and.nrem>0) then
                    frag(ifrag)%natm=nrem; allocate(frag(ifrag)%atm(nrem))
                    itmp=0
                    do iatm=1,ncenter_D
                        if (assigned(iatm)==0) then; itmp=itmp+1; frag(ifrag)%atm(itmp)=iatm; assigned(iatm)=ifrag; end if
                    end do
                    exit
                end if
                write(*,*) "Error: Empty input! Please input atom indices."
                cycle
            end if
            call str2arr(trim(c2000tmp),ntmp)
            if (ntmp<=0.or.ntmp>ncenter_D) then
                write(*,*) "Error: Invalid atom selection, please input again."
                cycle
            end if
            if (allocated(idxlist1)) deallocate(idxlist1)
            allocate(idxlist1(ntmp))
            call str2arr(trim(c2000tmp),ntmp,idxlist1)
            ierr=0
            do i1=1,ntmp
                idx=idxlist1(i1)
                if (idx<1.or.idx>ncenter_D) then
                    write(*,"(a,i6,a)") " Error: Atom index",idx," is out of range!"; ierr=1; exit
                else if (assigned(idx)/=0) then
                    write(*,"(a,i6,a,i4,a)") " Error: Atom",idx," is already in fragment",assigned(idx),"!"; ierr=1; exit
                end if
                do i2=1,i1-1
                    if (idxlist1(i2)==idx) then
                        write(*,"(a,i6,a)") " Error: Duplicate atom index",idx,"!"; ierr=1; exit
                    end if
                end do
                if (ierr/=0) exit
            end do
            if (ierr/=0) cycle
            call sorti4(idxlist1)
            frag(ifrag)%natm=ntmp; allocate(frag(ifrag)%atm(ntmp))
            frag(ifrag)%atm=idxlist1; assigned(idxlist1)=ifrag
            exit
        end do
    end do
    if (allocated(idxlist1)) deallocate(idxlist1)
    deallocate(assigned)
    exit
end do
deallocate(atmfrg,tmpidx)

! Map complex basis functions to each fragment via bascen_D
ntmp=0
write(*,"(/,a)") " Fragment summary:"
do ifrag=1,nfrag
    itmp=count([(any(frag(ifrag)%atm==bascen_D(ibas)),ibas=1,nbasis_D)])
    if (itmp==0) then
        write(*,"(a,i4,a)") " Error: Fragment",ifrag," has no basis functions!"
        return
    end if
    frag(ifrag)%nbas=itmp; allocate(frag(ifrag)%bas(itmp))
    itmp=0
    do ibas=1,nbasis_D
        if (any(frag(ifrag)%atm==bascen_D(ibas))) then; itmp=itmp+1; frag(ifrag)%bas(itmp)=ibas; end if
    end do
    ntmp=ntmp+frag(ifrag)%natm
    call arr2str_2(frag(ifrag)%atm,c2000tmp)
    write(*,"('  Frag',i3,':',i4,' atoms,',i5,' basis, Z =',f7.1,'  [',a,']')") &
        ifrag,frag(ifrag)%natm,frag(ifrag)%nbas,sum(a(frag(ifrag)%atm)%charge),trim(c2000tmp)
end do
if (ntmp<ncenter_D) then
    write(*,"(a,i0,a)") " Note: ",ncenter_D-ntmp," unassigned atom(s) act as electrostatic environment."
end if

! ===== Step 2: Select method, compute, and enter post-processing menu =====
do while(.true.)
    write(*,*)
    write(*,"(a)") " Choose method to calculate charge transfer integral:"
    write(*,"(a)") " 0 Return"
    write(*,"(a)") " 1 POD2L (Projection-Operator Diabatization 2 + Lowdin; using current file only, recommended!)"
    write(*,"(a)") " 2 DIPRO (Dimer Projection; requires wavefunction file of each fragment)"
    read(*,*) imethod
    if (imethod==0) return
    if (imethod/=1.and.imethod/=2) cycle

    call clear_frag_orbdata()
    if (imethod==1) then
        call run_POD2L(ierr)
    else
        call run_DIPRO(ierr)
    end if
    if (ierr==0) exit
end do

call print_default_results()

do while(.true.)
    write(*,*)
    call menutitle("Post-processing menu",10,1)
    write(*,"(a)") " 0 Return"
    write(*,"(a)") " 1 Calculate transfer integral between specified orbitals (or subspaces)"
    write(*,"(a)") " 2 Print frontier transfer integral matrix (HOMO-n ~ LUMO+m)"
    if (imethod==1) write(*,"(a)") " 3 Export POD2L diabatic orbitals to .mwfn file"
    read(*,*) isel
    if (isel==0) then
        return
    else if (isel==1) then
        call post_custom_coupling()
    else if (isel==2) then
        call post_frontier_matrix()
    else if (isel==3.and.imethod==1) then
        call post_export_pod2l_mwfn(ierr)
        if (ierr==2) return
    end if
end do

contains

integer function get_nmo_eff()
integer :: jmo
if (nindbasis>0.and.nindbasis<=nbasis) then
    get_nmo_eff=nindbasis
else
    get_nmo_eff=0
    do jmo=1,nbasis
        if (any(CObasa(:,jmo)/=0D0)) get_nmo_eff=jmo
    end do
end if
end function get_nmo_eff

subroutine clear_frag_orbdata()
integer :: kf,sp
do kf=1,nfrag
    do sp=1,2
        frag(kf)%s(sp)%norb=0; frag(kf)%s(sp)%idxH=0; frag(kf)%s(sp)%idxL=0
        if (allocated(frag(kf)%s(sp)%ene)) deallocate(frag(kf)%s(sp)%ene)
        if (allocated(frag(kf)%s(sp)%iso)) deallocate(frag(kf)%s(sp)%iso)
        if (allocated(frag(kf)%s(sp)%occ)) deallocate(frag(kf)%s(sp)%occ)
        if (allocated(frag(kf)%s(sp)%norm)) deallocate(frag(kf)%s(sp)%norm)
        if (allocated(frag(kf)%s(sp)%gam)) deallocate(frag(kf)%s(sp)%gam)
        if (allocated(frag(kf)%s(sp)%cloc)) deallocate(frag(kf)%s(sp)%cloc)
    end do
end do
end subroutine clear_frag_orbdata

! Symmetric/canonical Lowdin X = S^(-1/2) (dim n x nkeep) for arbitrary symmetric S
subroutine lowdin_invsqrt(Smat,n,thr,Xmat,nkeep,istat)
integer,intent(in) :: n
real*8,intent(in) :: Smat(n,n),thr
real*8,allocatable,intent(out) :: Xmat(:,:)
integer,intent(out) :: nkeep,istat
real*8,allocatable :: W(:,:),U(:,:),sval(:),Uscl(:,:)
integer :: k,jkeep

istat=0
allocate(W(n,n),U(n,n),sval(n))
W=0.5D0*(Smat+transpose(Smat))
call diagsymat(W,U,sval,istat)
if (istat/=0) return
nkeep=count(sval>thr)
if (nkeep==0) then; istat=2; return; end if
if (nkeep==n) then
    allocate(Uscl(n,n),Xmat(n,n))
    do k=1,n
        Uscl(:,k)=U(:,k)/dsqrt(sval(k))
    end do
    call dgemm('N','T',n,n,n,1D0,Uscl,n,U,n,0D0,Xmat,n)
else
    allocate(Xmat(n,nkeep))
    jkeep=0
    do k=1,n
        if (sval(k)>thr) then
            jkeep=jkeep+1; Xmat(:,jkeep)=U(:,k)/dsqrt(sval(k))
        end if
    end do
end if
end subroutine lowdin_invsqrt

! POD2L: block-diagonalize H_KS within each fragment's local orthogonal AO basis
subroutine run_POD2L(istat)
integer,intent(out) :: istat
integer :: sp,kf,nb,nk,k,j,iH
real*8 :: occmax,focc
logical :: has_partial
real*8,allocatable :: Tscl(:,:),Hks(:,:),Hff(:,:),Sff(:,:),Xf(:,:),tmp1(:,:),Htil(:,:),Ctil(:,:),Tsub(:,:)

istat=0
write(*,"(/,a)") " Original paper of POD2L: J. Chem. Theory Comput. 16, 7431-7443 (2020)"
write(*,"(/,a)") " Running POD2L block-diagonalization..."

nspin=nspin_D
allocate(Tscl(nbasis_D,nmo_eff_D),Hks(nbasis_D,nbasis_D))

do sp=1,nspin
    occmax=2D0; if (wfntype_D==1) occmax=1D0
    do k=1,nmo_eff_D
        Tscl(:,k)=dim_s(sp)%T(:,k)*dim_s(sp)%E(k)
    end do
    call dgemm('N','T',nbasis_D,nbasis_D,nmo_eff_D,1D0,Tscl,nbasis_D,dim_s(sp)%T,nbasis_D,0D0,Hks,nbasis_D)
    Hks=0.5D0*(Hks+transpose(Hks))

    do kf=1,nfrag
        nb=frag(kf)%nbas
        allocate(Hff(nb,nb),Sff(nb,nb))
        Hff=Hks(frag(kf)%bas,frag(kf)%bas)
        Sff=Sbas_D(frag(kf)%bas,frag(kf)%bas)
        call lowdin_invsqrt(Sff,nb,1D-7,Xf,nk,istat)
        if (istat/=0) then
            write(*,"(a,i4,a)") " Error: Overlap orthogonalization failed for fragment",kf,"!"
            deallocate(Hff,Sff); return
        end if
        if (nk<nb) write(*,"(a,i4,a,i5,a)") " Note: Fragment",kf," dropped",nb-nk," near-singular intra-fragment AOs."

        frag(kf)%s(sp)%norb=nk
        allocate(frag(kf)%s(sp)%ene(nk),frag(kf)%s(sp)%occ(nk),frag(kf)%s(sp)%norm(nk), &
            frag(kf)%s(sp)%gam(nk,nmo_eff_D),frag(kf)%s(sp)%cloc(nb,nk))
        allocate(tmp1(nk,nb),Htil(nk,nk),Ctil(nk,nk),Tsub(nb,nmo_eff_D))

        call dgemm('T','N',nk,nb,nb,1D0,Xf,nb,Hff,nb,0D0,tmp1,nk)
        call dgemm('N','N',nk,nk,nb,1D0,tmp1,nk,Xf,nb,0D0,Htil,nk)
        Htil=0.5D0*(Htil+transpose(Htil))
        call diagsymat(Htil,Ctil,frag(kf)%s(sp)%ene,istat)
        if (istat/=0) then
            write(*,"(a,i4,a)") " Error: Local Hamiltonian diagonalization failed for fragment",kf,"!"
            deallocate(Hff,Sff,Xf,tmp1,Htil,Ctil,Tsub); return
        end if
        call dgemm('N','N',nb,nk,nk,1D0,Xf,nb,Ctil,nk,0D0,frag(kf)%s(sp)%cloc,nb)

        Tsub=dim_s(sp)%T(frag(kf)%bas,:)
        call dgemm('T','N',nk,nmo_eff_D,nb,1D0,frag(kf)%s(sp)%cloc,nb,Tsub,nb,0D0,frag(kf)%s(sp)%gam,nk)

        has_partial=.false.
        do j=1,nk
            frag(kf)%s(sp)%occ(j)=sum(dim_s(sp)%occ*frag(kf)%s(sp)%gam(j,:)**2)
            frag(kf)%s(sp)%norm(j)=sum(frag(kf)%s(sp)%gam(j,:)**2)
            focc=frag(kf)%s(sp)%occ(j)/occmax
            if (focc>=0.25D0.and.focc<0.75D0) has_partial=.true.
        end do
        iH=0
        do j=nk,1,-1
            focc=frag(kf)%s(sp)%occ(j)/occmax
            if ((has_partial.and.focc>=0.25D0).or.(.not.has_partial.and.focc>=0.5D0)) then
                iH=j; exit
            end if
        end do
        if (has_partial.and.iH>0) then
            write(*,"(a,i0,a,i0,a,f6.3,a)") " Note: Partial occ on frag ",kf," (orb ",iH,", occ=", &
                frag(kf)%s(sp)%occ(iH),"); set as HOMO/SOMO."
        end if
        frag(kf)%s(sp)%idxH=iH
        frag(kf)%s(sp)%idxL=0; if (iH<nk) frag(kf)%s(sp)%idxL=iH+1

        deallocate(Hff,Sff,Xf,tmp1,Htil,Ctil,Tsub)
    end do
end do
deallocate(Tscl,Hks)
end subroutine run_POD2L

! DIPRO: load each fragment wavefunction (auto noCP/CP), validate, project onto complex MOs, restore complex
subroutine run_DIPRO(istat)
integer,intent(out) :: istat
integer :: kf,jf,sp,sd,nmo_m,nb_m,im,id,j,k,sh_m,sh_d,ib_d,icnt,nsh_m,nsh_d,p0_m,p0_d,nshc
integer,allocatable :: map_atm(:),map_bas(:),used_atm(:),shprim0_m(:),shlist_m(:),shlist_d(:)
real*8 :: dist2,bestd2,eH,eL
real*8,allocatable :: Tsub(:,:)
character(len=200) :: fpath

istat=0
write(*,"(/,a)") " Citation of DIPRO method: Phys. Chem. Chem. Phys., 12, 11103-11113 (2010)"

do kf=1,nfrag
    do while(.true.)
        write(*,"(/,a,i0)") " Input wavefunction path of fragment ",kf
        write(*,*) "e.g. D:\test\mono.fch. Input 0 can return"
        read(*,"(a)") fpath
        call remove_quotemark(fpath); fpath=adjustl(fpath)
        if (trim(fpath)=="0") then; istat=1; return; end if
        inquire(file=trim(fpath),exist=alive)
        if (alive) then; frag(kf)%fname=trim(fpath); exit; end if
        write(*,*) "Error: File not found, please input again"
    end do
end do

nspin=nspin_D
do kf=1,nfrag
    write(*,"(/,a,i4,a)") " Loading fragment",kf," wavefunction: "//trim(frag(kf)%fname)
    call dealloall(0)
    call readinfile(trim(frag(kf)%fname),1)
    if (.not.allocated(CObasa).or.ifPBC>0.or.(wfntype/=0.and.wfntype/=1)) then
        write(*,"(a,i0,a)") " Error: Fragment ",kf," must be non-PBC single-det (R/U) with basis info!"
        istat=1; goto 800
    end if
    frag(kf)%wfntype=wfntype
    nmo_m=get_nmo_eff(); nb_m=nbasis
    if (nmo_m<=0) then
        write(*,"(a,i4,a)") " Error: No valid MOs found in fragment",kf,"!"; istat=1; goto 800
    end if

    allocate(shprim0_m(nshell),map_bas(nb_m))
    icnt=1
    do sh_m=1,nshell
        shprim0_m(sh_m)=icnt; icnt=icnt+shcon(sh_m)
    end do
    map_bas=0

    if (ncenter==frag(kf)%natm) then
        ! Standard noCP monomer: match atoms by element + coordinates and verify shells/basis
        if (nb_m/=frag(kf)%nbas) then
            write(*,"(a,i4,a,i6,a,i6,a)") " Error: Fragment",kf," has",nb_m," AOs, complex has",frag(kf)%nbas," on those atoms!"
            deallocate(shprim0_m,map_bas); istat=1; goto 800
        end if
        allocate(map_atm(ncenter),used_atm(frag(kf)%natm))
        used_atm=0
        do im=1,ncenter
            bestd2=1D99; k=0
            do j=1,frag(kf)%natm
                if (used_atm(j)/=0.or.a(im)%index/=atm_idx_D(frag(kf)%atm(j))) cycle
                dist2=(a(im)%x-atm_xyz_D(1,frag(kf)%atm(j)))**2 + &
                      (a(im)%y-atm_xyz_D(2,frag(kf)%atm(j)))**2 + &
                      (a(im)%z-atm_xyz_D(3,frag(kf)%atm(j)))**2
                if (dist2<bestd2) then; bestd2=dist2; k=j; end if
            end do
            if (k==0.or.bestd2>=1D-6) then
                write(*,"(a,i0,a,i0,a)") " Error: Coords/element of frag ",kf," atom ",im," mismatch complex!"
                if (k>0) write(*,"(a,f10.5,a)") "        Nearest deviation =",dsqrt(bestd2)*b2a," Angstrom."
                write(*,"(a)") "        Hint: Use identical unrotated coords (NoSymm in Gaussian)."
                deallocate(map_atm,used_atm,shprim0_m,map_bas); istat=1; goto 800
            end if
            used_atm(k)=1; map_atm(im)=frag(kf)%atm(k)
        end do

        do im=1,ncenter
            id=map_atm(im)
            nsh_m=count(shcen(1:nshell)==im); nsh_d=count(shcen_D==id)
            if (nsh_m/=nsh_d) then
                write(*,"(a,i4,a,i5,a)") " Error: Basis shell count mismatch on fragment",kf," atom",im,"!"
                deallocate(map_atm,used_atm,shprim0_m,map_bas); istat=1; goto 800
            end if
            allocate(shlist_m(nsh_m),shlist_d(nsh_d))
            shlist_m=pack([(j,j=1,nshell)],shcen(1:nshell)==im)
            shlist_d=pack([(j,j=1,nshell_D)],shcen_D==id)
            do k=1,nsh_m
                sh_m=shlist_m(k); sh_d=shlist_d(k)
                p0_m=shprim0_m(sh_m); p0_d=shprim0_D(sh_d); nshc=shcon(sh_m)
                if (shtype(sh_m)/=shtype_D(sh_d).or.shcon(sh_m)/=shcon_D(sh_d) &
                    .or.maxval(abs(primshexp(p0_m:p0_m+nshc-1)-primshexp_D(p0_d:p0_d+nshc-1)))>1D-5 &
                    .or.maxval(abs(primshcoeff(p0_m:p0_m+nshc-1)-primshcoeff_D(p0_d:p0_d+nshc-1)))>1D-5) then
                    write(*,"(a,i4,a,i5,a)") " Error: Basis set mismatch on fragment",kf," atom",im,"!"
                    deallocate(shlist_m,shlist_d,map_atm,used_atm,shprim0_m,map_bas); istat=1; goto 800
                end if
            end do
            deallocate(shlist_m,shlist_d)
            ib_d=0
            do j=1,nb_m
                if (bascen(j)/=im) cycle
                do
                    ib_d=ib_d+1
                    if (ib_d>nbasis_D) exit
                    if (bascen_D(ib_d)==id) exit
                end do
                if (ib_d>nbasis_D.or.bastype(j)/=bastype_D(ib_d)) then
                    write(*,"(a,i4,a,i5,a)") " Error: Basis ordering mismatch on fragment",kf," atom",im,"!"
                    deallocate(map_atm,used_atm,shprim0_m,map_bas); istat=1; goto 800
                end if
                map_bas(j)=ib_d
            end do
        end do
        deallocate(map_atm,used_atm)

    else if (ncenter==ncenter_D.and.nb_m==nbasis_D) then
        ! Counterpoise (CP) monomer with ghost atoms
        write(*,"(a,i4,a)") "   Detected counterpoise (CP) basis set for fragment",kf,"."
        if (any(a(:)%index/=atm_idx_D.and.a(:)%index/=0) &
            .or.maxval(abs(a(:)%x-atm_xyz_D(1,:)))>1D-3 &
            .or.maxval(abs(a(:)%y-atm_xyz_D(2,:)))>1D-3 &
            .or.maxval(abs(a(:)%z-atm_xyz_D(3,:)))>1D-3 &
            .or.nshell/=nshell_D.or.nprimshell/=nprimshell_D &
            .or.any(shtype(1:nshell)/=shtype_D).or.any(shcen(1:nshell)/=shcen_D).or.any(shcon(1:nshell)/=shcon_D) &
            .or.maxval(abs(primshexp(1:nprimshell)-primshexp_D))>1D-5 &
            .or.maxval(abs(primshcoeff(1:nprimshell)-primshcoeff_D))>1D-5) then
            write(*,"(a,i4,a)") " Error: Geometry or basis mismatch in CP fragment",kf,"!"
            deallocate(shprim0_m,map_bas); istat=1; goto 800
        end if
        map_bas=[(j,j=1,nbasis_D)]
    else
        write(*,"(a,i4,a,i5,a,i5,a,i5,a)") " Error: Fragment",kf," has",ncenter," atoms, expected", &
            frag(kf)%natm," (noCP) or",ncenter_D," (CP)!"
        deallocate(shprim0_m,map_bas); istat=1; goto 800
    end if
    deallocate(shprim0_m)

    ! Promote to unrestricted mode if this monomer is open-shell while previous ones were closed-shell
    if (wfntype==1.and.nspin==1) then
        nspin=2
        do jf=1,kf-1
            frag(jf)%s(1)%occ=0.5D0*frag(jf)%s(1)%occ
            frag(jf)%s(2)=frag(jf)%s(1)
        end do
    end if

    allocate(Tsub(nb_m,nmo_eff_D))
    do sp=1,nspin
        sd=min(sp,nspin_D)
        Tsub=dim_s(sd)%T(map_bas,:)
        frag(kf)%s(sp)%norb=nmo_m
        allocate(frag(kf)%s(sp)%ene(nmo_m),frag(kf)%s(sp)%iso(nmo_m),frag(kf)%s(sp)%occ(nmo_m), &
            frag(kf)%s(sp)%norm(nmo_m),frag(kf)%s(sp)%gam(nmo_m,nmo_eff_D))
        if (sp==2.and.wfntype==1) then
            call dgemm('T','N',nmo_m,nmo_eff_D,nb_m,1D0,CObasb,nb_m,Tsub,nb_m,0D0,frag(kf)%s(sp)%gam,nmo_m)
            frag(kf)%s(sp)%iso=MOene(nb_m+1:nb_m+nmo_m); frag(kf)%s(sp)%occ=MOocc(nb_m+1:nb_m+nmo_m)
        else
            call dgemm('T','N',nmo_m,nmo_eff_D,nb_m,1D0,CObasa,nb_m,Tsub,nb_m,0D0,frag(kf)%s(sp)%gam,nmo_m)
            frag(kf)%s(sp)%iso=MOene(1:nmo_m)
            if (nspin==2.and.wfntype==0) then
                frag(kf)%s(sp)%occ=0.5D0*MOocc(1:nmo_m)
            else
                frag(kf)%s(sp)%occ=MOocc(1:nmo_m)
            end if
        end if
        eH=-1D99; eL=1D99
        frag(kf)%s(sp)%idxH=0; frag(kf)%s(sp)%idxL=0
        do j=1,nmo_m
            frag(kf)%s(sp)%ene(j)=sum(dim_s(sd)%E*frag(kf)%s(sp)%gam(j,:)**2)
            frag(kf)%s(sp)%norm(j)=sum(frag(kf)%s(sp)%gam(j,:)**2)
            if (frag(kf)%s(sp)%occ(j)>0.5D0) then
                if (frag(kf)%s(sp)%iso(j)>=eH) then; eH=frag(kf)%s(sp)%iso(j); frag(kf)%s(sp)%idxH=j; end if
            else
                if (frag(kf)%s(sp)%iso(j)<eL) then; eL=frag(kf)%s(sp)%iso(j); frag(kf)%s(sp)%idxL=j; end if
            end if
        end do
    end do
    deallocate(Tsub,map_bas)

    if (frag(kf)%s(1)%idxH>0) then
        if (abs(frag(kf)%s(1)%norm(frag(kf)%s(1)%idxH)-1D0)>1D-2) then
            write(*,"(a,i4,a,f10.6,a)") " Warning: Projection norm ||gamma||^2 of fragment",kf, &
                " HOMO is",frag(kf)%s(1)%norm(frag(kf)%s(1)%idxH)," (deviates from 1.0)!"
        end if
    end if
end do

800 continue
write(*,"(/,a)") " Reloading initial complex wavefunction "//trim(fileD_bak)//"..."
call dealloall(0)
call readinfile(trim(fileD_bak),1)
filename=trim(fileD_bak)
if (.not.allocated(Sbas)) call genSbas_curr
end subroutine run_DIPRO

! Build (n1+n2) x (n1+n2) subspace Hamiltonian and overlap matrices for fragments f1, f2
subroutine build_subspace_HS(f1,f2,sp,idx1,n1,idx2,n2,Hsub,Ssub)
integer,intent(in) :: f1,f2,sp,n1,n2,idx1(n1),idx2(n2)
real*8,intent(out) :: Hsub(n1+n2,n1+n2),Ssub(n1+n2,n1+n2)
integer :: i,j,ntot,sd,nb1,nb2
real*8,allocatable :: G1(:,:),G2(:,:),C1(:,:),C2(:,:),S12_ao(:,:),tmp(:,:)

ntot=n1+n2; sd=min(sp,nspin_D)
Hsub=0D0; Ssub=0D0
allocate(G1(n1,nmo_eff_D),G2(n2,nmo_eff_D))
G1=frag(f1)%s(sp)%gam(idx1,:)
G2=frag(f2)%s(sp)%gam(idx2,:)

do i=1,n1
    do j=1,n2
        Hsub(i,n1+j)=sum(G1(i,:)*dim_s(sd)%E*G2(j,:))
        Hsub(n1+j,i)=Hsub(i,n1+j)
    end do
end do

if (imethod==1) then
    do i=1,n1; Hsub(i,i)=frag(f1)%s(sp)%ene(idx1(i)); Ssub(i,i)=1D0; end do
    do j=1,n2; Hsub(n1+j,n1+j)=frag(f2)%s(sp)%ene(idx2(j)); Ssub(n1+j,n1+j)=1D0; end do
    nb1=frag(f1)%nbas; nb2=frag(f2)%nbas
    allocate(C1(nb1,n1),C2(nb2,n2),S12_ao(nb1,nb2),tmp(n1,nb2))
    C1=frag(f1)%s(sp)%cloc(:,idx1); C2=frag(f2)%s(sp)%cloc(:,idx2)
    S12_ao=Sbas_D(frag(f1)%bas,frag(f2)%bas)
    call dgemm('T','N',n1,nb2,nb1,1D0,C1,nb1,S12_ao,nb1,0D0,tmp,n1)
    call dgemm('N','N',n1,n2,nb2,1D0,tmp,n1,C2,nb2,0D0,Ssub(1:n1,n1+1:ntot),n1)
    Ssub(n1+1:ntot,1:n1)=transpose(Ssub(1:n1,n1+1:ntot))
    deallocate(C1,C2,S12_ao,tmp)
else
    do i=1,n1
        do j=i,n1
            Hsub(i,j)=sum(G1(i,:)*dim_s(sd)%E*G1(j,:)); Ssub(i,j)=sum(G1(i,:)*G1(j,:))
            Hsub(j,i)=Hsub(i,j); Ssub(j,i)=Ssub(i,j)
        end do
    end do
    do i=1,n2
        do j=i,n2
            Hsub(n1+i,n1+j)=sum(G2(i,:)*dim_s(sd)%E*G2(j,:)); Ssub(n1+i,n1+j)=sum(G2(i,:)*G2(j,:))
            Hsub(n1+j,n1+i)=Hsub(n1+i,n1+j); Ssub(n1+j,n1+i)=Ssub(n1+i,n1+j)
        end do
    end do
    do i=1,n1
        do j=1,n2
            Ssub(i,n1+j)=sum(G1(i,:)*G2(j,:)); Ssub(n1+j,i)=Ssub(i,n1+j)
        end do
    end do
end if
deallocate(G1,G2)
end subroutine build_subspace_HS

! Symmetric Lowdin orthogonalization: H_eff = S^(-1/2) * H * S^(-1/2)
subroutine eval_lowdin_subspace(Hsub,Ssub,n1,n2,Heff,Sinvsqrt,sv,Jeff_12,Jeff_21,Jrss,istat)
integer,intent(in) :: n1,n2
real*8,intent(in) :: Hsub(n1+n2,n1+n2),Ssub(n1+n2,n1+n2)
real*8,intent(out) :: Heff(n1+n2,n1+n2),Sinvsqrt(n1+n2,n1+n2),sv(min(n1,n2)),Jeff_12,Jeff_21,Jrss
integer,intent(out) :: istat
integer :: ntot,nkeep
real*8 :: frob2
real*8,allocatable :: Xtmp(:,:),tmp(:,:),Jblk(:,:),Usvd(:,:),Vsvd(:,:)

ntot=n1+n2
Heff=0D0; Sinvsqrt=0D0; sv=0D0; Jeff_12=0D0; Jeff_21=0D0; Jrss=0D0
call lowdin_invsqrt(Ssub,ntot,1D-8,Xtmp,nkeep,istat)
if (istat/=0.or.nkeep/=ntot) then
    istat=1; if (allocated(Xtmp)) deallocate(Xtmp); return
end if
Sinvsqrt=Xtmp; deallocate(Xtmp)

allocate(tmp(ntot,ntot),Jblk(n1,n2))
call dgemm('N','N',ntot,ntot,ntot,1D0,Sinvsqrt,ntot,Hsub,ntot,0D0,tmp,ntot)
call dgemm('N','N',ntot,ntot,ntot,1D0,tmp,ntot,Sinvsqrt,ntot,0D0,Heff,ntot)
Heff=0.5D0*(Heff+transpose(Heff))
Jblk=Heff(1:n1,n1+1:ntot)
frob2=sum(Jblk**2)
Jrss=dsqrt(frob2); Jeff_12=dsqrt(frob2/dble(n1)); Jeff_21=dsqrt(frob2/dble(n2))
if (min(n1,n2)==1) then
    sv(1)=Jrss
else
    allocate(Usvd(n1,n1),Vsvd(n2,n2))
    call SVDmat(1,Jblk,Usvd,Vsvd,sv,istat)
    deallocate(Usvd,Vsvd)
end if
deallocate(tmp,Jblk)
end subroutine eval_lowdin_subspace

! Collect near-degenerate orbitals within deg_thr_au of iref on same occ/vir side
subroutine find_deg_subspace(kf,sp,iref,is_occ,idx_out,ng)
integer,intent(in) :: kf,sp,iref
logical,intent(in) :: is_occ
integer,allocatable,intent(out) :: idx_out(:)
integer,intent(out) :: ng
integer :: j,jmin,jmax,norb_f,icnt
real*8 :: eref,ej

norb_f=frag(kf)%s(sp)%norb
if (iref<=0.or.iref>norb_f) then; ng=0; allocate(idx_out(0)); return; end if
if (imethod==2) then; eref=frag(kf)%s(sp)%iso(iref); else; eref=frag(kf)%s(sp)%ene(iref); end if
if (is_occ) then
    jmin=1; jmax=max(frag(kf)%s(sp)%idxH,iref)
else
    jmin=min(max(frag(kf)%s(sp)%idxL,1),iref); jmax=norb_f
end if
ng=0
do j=jmin,jmax
    if (imethod==2) then; ej=frag(kf)%s(sp)%iso(j); else; ej=frag(kf)%s(sp)%ene(j); end if
    if (abs(ej-eref)<=deg_thr_au) ng=ng+1
end do
allocate(idx_out(ng))
icnt=0
do j=jmin,jmax
    if (imethod==2) then; ej=frag(kf)%s(sp)%iso(j); else; ej=frag(kf)%s(sp)%ene(j); end if
    if (abs(ej-eref)<=deg_thr_au) then; icnt=icnt+1; idx_out(icnt)=j; end if
end do
end subroutine find_deg_subspace

character(len=5) function orb_rel_label(iorb,iH,iL)
integer,intent(in) :: iorb,iH,iL
character(len=16) :: buf
if (iH>0.and.iorb==iH) then
    orb_rel_label="H    "
else if (iL>0.and.iorb==iL) then
    orb_rel_label="L    "
else if (iH>0.and.iorb<iH) then
    write(buf,"('H-',i0)") iH-iorb; orb_rel_label=buf(1:5)
else if (iL>0.and.iorb>iL) then
    write(buf,"('L+',i0)") iorb-iL; orb_rel_label=buf(1:5)
else
    write(buf,"(i0)") iorb; orb_rel_label=buf(1:5)
end if
end function orb_rel_label

subroutine print_one_pair(f1,f2,sp,o1,o2,H2,S2,Heff2)
integer,intent(in) :: f1,f2,sp,o1,o2
real*8,intent(in) :: H2(2,2),S2(2,2),Heff2(2,2)
write(*,"('  Orbitals          : Frag',i2,' orb',i4,' (',a,') <--> Frag',i2,' orb',i4,' (',a,')')") &
    f1,o1,trim(orb_rel_label(o1,frag(f1)%s(sp)%idxH,frag(f1)%s(sp)%idxL)), &
    f2,o2,trim(orb_rel_label(o2,frag(f2)%s(sp)%idxH,frag(f2)%s(sp)%idxL))
write(*,"('  Raw site energies : e_1 =',f10.4,' eV,  e_2 =',f10.4,' eV')") H2(1,1)*au2eV,H2(2,2)*au2eV
write(*,"('  Raw coupling/ovlp : J_12 =',f11.4,' meV,  S_12 =',f10.6)") H2(1,2)*au2meV,S2(1,2)
write(*,"('  Eff. site energies: e_1^eff =',f10.4,' eV,  e_2^eff =',f10.4,' eV')") Heff2(1,1)*au2eV,Heff2(2,2)*au2eV
write(*,"('  Site energy diff. : Delta_e =',f11.4,' meV  (',f9.4,' eV)')") &
    (Heff2(1,1)-Heff2(2,2))*au2meV,(Heff2(1,1)-Heff2(2,2))*au2eV
write(*,"('  J_eff (signed)    :',f12.4,' meV')") Heff2(1,2)*au2meV
write(*,"('  |J_eff|           :',f12.4,' meV |',f10.6,' eV |',f12.8,' a.u.')") &
    abs(Heff2(1,2))*au2meV,abs(Heff2(1,2))*au2eV,abs(Heff2(1,2))
end subroutine print_one_pair

subroutine print_subspace_report(f1,f2,sp,idx1,n1,idx2,n2,Heff,sv,Jeff12,Jeff21,Jrss)
integer,intent(in) :: f1,f2,sp,n1,n2,idx1(n1),idx2(n2)
real*8,intent(in) :: Heff(n1+n2,n1+n2),sv(min(n1,n2)),Jeff12,Jeff21,Jrss
integer :: i,j
write(*,"('  Block-Lowdin J_eff matrix [meV] (rows: Frag',i2,', cols: Frag',i2,'):')") f1,f2
write(*,"(10x,100(i6,1x,a5))") (idx2(j),orb_rel_label(idx2(j),frag(f2)%s(sp)%idxH,frag(f2)%s(sp)%idxL),j=1,n2)
do i=1,n1
    write(*,"(i5,1x,a4,100f12.4)") idx1(i),orb_rel_label(idx1(i),frag(f1)%s(sp)%idxH,frag(f1)%s(sp)%idxL), &
        (Heff(i,n1+j)*au2meV,j=1,n2)
end do
write(*,"('  Principal couplings (SVD) [meV]:',4f10.4)") sv(1:min(min(n1,n2),10))*au2meV
write(*,"('  State-avg J_eff (1->2):',f11.4,' meV |',f10.6,' eV')") Jeff12*au2meV,Jeff12*au2eV
if (n1/=n2) write(*,"('  State-avg J_eff (2->1):',f11.4,' meV |',f10.6,' eV')") Jeff21*au2meV,Jeff21*au2eV
write(*,"('  Root-sum-square J_RSS :',f11.4,' meV |',f10.6,' eV')") Jrss*au2meV,Jrss*au2eV
end subroutine print_subspace_report

! Print default summary for all fragments and pairs
subroutine print_default_results()
integer :: sp,kf,f1,f2,j,j1,j2,iH,iL,nwin,g1,g2,istat,o1,o2
integer,allocatable :: sub1(:),sub2(:)
real*8 :: H2(2,2),S2(2,2),Heff2(2,2),X2(2,2),sv1(1),Jeff12,Jeff21,Jrss
real*8,allocatable :: Hsub(:,:),Ssub(:,:),Heff(:,:),Xsub(:,:),sv(:)
character(len=24) :: spintag,mname

mname="POD2L"; if (imethod==2) mname="DIPRO"
nwin=2; if (nfrag>3) nwin=1

do sp=1,nspin
    if (nspin==1) then; spintag="Restricted (Alpha&Beta)"
    else if (sp==1) then; spintag="Alpha spin"
    else; spintag="Beta spin"
    end if
    write(*,*)
    call menutitle(trim(mname)//" Results ["//trim(spintag)//"]",12,1)

    do kf=1,nfrag
        iH=frag(kf)%s(sp)%idxH; iL=frag(kf)%s(sp)%idxL
        j1=max(1,iH-nwin); if (iH<=0) j1=1
        j2=min(frag(kf)%s(sp)%norb,max(iL,iH+1)+nwin)
        write(*,"(/,' Fragment',i3,' frontier orbitals (HOMO =',i5,', LUMO =',i5,'):')") kf,iH,iL
        if (imethod==1) then
            write(*,"(a)") "    Orb  Label   Site_E(eV)    Proj.Occ   ||gamma||^2"
            do j=j1,j2
                write(*,"(i7,2x,a5,f13.4,f11.4,f13.6)") j,orb_rel_label(j,iH,iL), &
                    frag(kf)%s(sp)%ene(j)*au2eV,frag(kf)%s(sp)%occ(j),frag(kf)%s(sp)%norm(j)
            end do
        else
            write(*,"(a)") "    Orb  Label   Iso_E(eV)    Site_E(eV)     Occ    ||gamma||^2"
            do j=j1,j2
                write(*,"(i7,2x,a5,2f13.4,f9.3,f13.6)") j,orb_rel_label(j,iH,iL), &
                    frag(kf)%s(sp)%iso(j)*au2eV,frag(kf)%s(sp)%ene(j)*au2eV, &
                    frag(kf)%s(sp)%occ(j),frag(kf)%s(sp)%norm(j)
            end do
        end if
    end do

    do j=1,2
        write(*,*)
        if (j==1) then; call menutitle("Hole Transfer Integral (HOMO - HOMO)",8,1)
        else;           call menutitle("Electron Transfer Integral (LUMO - LUMO)",8,1)
        end if
        if (nfrag>2) write(*,"(a)") " Pair   J_raw(meV)     S_12   e1_eff(eV) e2_eff(eV)  J_eff(meV) |J_eff|(eV)"
        do f1=1,nfrag-1
            do f2=f1+1,nfrag
                if (j==1) then; o1=frag(f1)%s(sp)%idxH; o2=frag(f2)%s(sp)%idxH
                else;           o1=frag(f1)%s(sp)%idxL; o2=frag(f2)%s(sp)%idxL
                end if
                if (o1<=0.or.o2<=0) then
                    if (nfrag==2) then; write(*,"(a)") "  Not available (missing occupied/virtual orbital)."
                    else; write(*,"(' ',i2,'-',i2,'  (not available)')") f1,f2; end if
                    cycle
                end if
                call build_subspace_HS(f1,f2,sp,[o1],1,[o2],1,H2,S2)
                call eval_lowdin_subspace(H2,S2,1,1,Heff2,X2,sv1,Jeff12,Jeff21,Jrss,istat)
                if (istat/=0) then
                    write(*,"('  Pair',i2,'-',i2,': Lowdin orthogonalization failed (|S| ~ 1).')") f1,f2
                    cycle
                end if
                if (nfrag==2) then
                    call print_one_pair(f1,f2,sp,o1,o2,H2,S2,Heff2)
                else
                    write(*,"(' ',i2,'-',i2,f12.4,f11.6,2f11.4,f12.4,f12.6)") f1,f2, &
                        H2(1,2)*au2meV,S2(1,2),Heff2(1,1)*au2eV,Heff2(2,2)*au2eV, &
                        Heff2(1,2)*au2meV,abs(Heff2(1,2))*au2eV
                end if
                call find_deg_subspace(f1,sp,o1,(j==1),sub1,g1)
                call find_deg_subspace(f2,sp,o2,(j==1),sub2,g2)
                if (g1>1.or.g2>1) then
                    allocate(Hsub(g1+g2,g1+g2),Ssub(g1+g2,g1+g2),Heff(g1+g2,g1+g2),Xsub(g1+g2,g1+g2),sv(min(g1,g2)))
                    call build_subspace_HS(f1,f2,sp,sub1,g1,sub2,g2,Hsub,Ssub)
                    call eval_lowdin_subspace(Hsub,Ssub,g1,g2,Heff,Xsub,sv,Jeff12,Jeff21,Jrss,istat)
                    if (istat==0) then
                        if (nfrag==2) then
                            write(*,"(/,'  * Near-degenerate subspace (<=',f4.2,' eV): Frag 1 (',i0,') x Frag 2 (',i0,')')") &
                                deg_thr_eV,g1,g2
                            call print_subspace_report(f1,f2,sp,sub1,g1,sub2,g2,Heff,sv,Jeff12,Jeff21,Jrss)
                        else
                            write(*,"('  [Deg ',i0,'x',i0,' <=',f4.2,' eV] J_eff(1->2)=',f9.3,' meV, J_RSS=',f9.3,' meV')") &
                                g1,g2,deg_thr_eV,Jeff12*au2meV,Jrss*au2meV
                            write(*,"('  SVD couplings [meV]:',5f10.3)") sv(1:min(min(g1,g2),10))*au2meV
                        end if
                    end if
                    deallocate(Hsub,Ssub,Heff,Xsub,sv)
                end if
                deallocate(sub1,sub2)
            end do
        end do
    end do
end do
end subroutine print_default_results

! Parse orbital selection string for one fragment: supports integers, ranges ("20-21", "h-1:h"), and h/l labels
subroutine parse_frag_orbsel(inpstr,iH,iL,norb_f,idx_out,nsel,istat)
character(len=*),intent(in) :: inpstr
integer,intent(in) :: iH,iL,norb_f
integer,allocatable,intent(out) :: idx_out(:)
integer,intent(out) :: nsel,istat
character(len=200) :: s,tok
integer :: pos1,pos2,icol,idash,v1,v2,k,cap
integer,allocatable :: buf(:)

istat=0; nsel=0; s=adjustl(inpstr)
call struc2lc(s)
if (len_trim(s)==0) then; istat=1; allocate(idx_out(0)); return; end if
cap=max(16,norb_f); allocate(buf(cap))

pos1=1
do while(pos1<=len_trim(s))
    pos2=index(s(pos1:len_trim(s)),',')
    if (pos2==0) then
        tok=adjustl(s(pos1:len_trim(s))); pos1=len_trim(s)+1
    else
        tok=adjustl(s(pos1:pos1+pos2-2)); pos1=pos1+pos2
    end if
    if (len_trim(tok)==0) cycle
    icol=index(tok,':')
    if (icol>0) then
        call parse_one_orbtok(tok(1:icol-1),iH,iL,v1,istat)
        if (istat==0) call parse_one_orbtok(tok(icol+1:len_trim(tok)),iH,iL,v2,istat)
    else if (index(tok,'h')==0.and.index(tok,'l')==0.and.index(tok,'-')>1) then
        idash=index(tok,'-')
        read(tok(1:idash-1),*,iostat=istat) v1
        if (istat==0) read(tok(idash+1:len_trim(tok)),*,iostat=istat) v2
    else
        call parse_one_orbtok(tok,iH,iL,v1,istat); v2=v1
    end if
    if (istat/=0) exit
    if (v1>v2) then; k=v1; v1=v2; v2=k; end if
    do k=v1,v2
        if (k<1.or.k>norb_f) then; istat=1; exit; end if
        if (any(buf(1:nsel)==k)) cycle
        if (nsel>=cap) then; istat=1; exit; end if
        nsel=nsel+1; buf(nsel)=k
    end do
    if (istat/=0) exit
end do

if (istat/=0.or.nsel==0) then
    istat=1; allocate(idx_out(0))
else
    allocate(idx_out(nsel)); idx_out=buf(1:nsel)
end if
deallocate(buf)
end subroutine parse_frag_orbsel

subroutine parse_one_orbtok(tok,iH,iL,idx_out,istat)
character(len=*),intent(in) :: tok
integer,intent(in) :: iH,iL
integer,intent(out) :: idx_out,istat
character(len=64) :: s
integer :: off,lt
istat=0; idx_out=0; s=adjustl(tok); lt=len_trim(s)
if (lt==0) then; istat=1; return; end if
if (s(1:1)=='h'.or.s(1:1)=='l') then
    if ((s(1:1)=='h'.and.iH<=0).or.(s(1:1)=='l'.and.iL<=0)) then; istat=1; return; end if
    off=0
    if (lt>1) then
        if (s(2:2)/='-'.and.s(2:2)/='+') then; istat=1; return; end if
        read(s(2:lt),*,iostat=istat) off
        if (istat/=0) return
    end if
    if (s(1:1)=='h') then; idx_out=iH+off; else; idx_out=iL+off; end if
else
    read(s(1:lt),*,iostat=istat) idx_out
end if
end subroutine parse_one_orbtok

subroutine ask_frag_pair(f1,f2,istat)
integer,intent(out) :: f1,f2,istat
istat=0
if (nfrag==2) then; f1=1; f2=2; return; end if
write(*,"(a,i3,a)") " Input indices of two fragments (1 to",nfrag,"), e.g. 1,2 (0 to cancel):"
read(*,"(a)") c200tmp; c200tmp=adjustl(c200tmp)
if (trim(c200tmp)=="0".or.len_trim(c200tmp)==0) then; istat=1; return; end if
read(c200tmp,*,iostat=istat) f1,f2
if (istat/=0.or.f1<1.or.f1>nfrag.or.f2<1.or.f2>nfrag.or.f1==f2) then
    write(*,*) "Error: Invalid fragment pair!"; istat=1
end if
end subroutine ask_frag_pair

subroutine post_custom_coupling()
integer :: f1,f2,sp,sp1,sp2,m1,m2,istat
integer,allocatable :: s1(:),s2(:)
real*8,allocatable :: Hsub(:,:),Ssub(:,:),Heff(:,:),Xsub(:,:),sv(:)
real*8 :: Jeff12,Jeff21,Jrss
character(len=200) :: str1,str2

call ask_frag_pair(f1,f2,istat)
if (istat/=0) return
if (nspin==1) then
    sp1=1; sp2=1
else
    write(*,*) "Choose spin channel:  1=Alpha,  2=Beta,  3=Both"
    read(*,*) sp
    sp1=1; sp2=2
    if (sp==1) sp2=1
    if (sp==2) sp1=2
end if
write(*,"(a,i0,a)") " Input orbital(s) of frag ",f1," (e.g. h, l, h-1, 21, h-1:h, 20-21):"
read(*,"(a)") str1
write(*,"(a,i0,a)") " Input orbital(s) of frag ",f2," (e.g. h, l, h-1, 21, h-1:h, 20-21):"
read(*,"(a)") str2

do sp=sp1,sp2
    call parse_frag_orbsel(str1,frag(f1)%s(sp)%idxH,frag(f1)%s(sp)%idxL,frag(f1)%s(sp)%norb,s1,m1,istat)
    if (istat/=0) then; write(*,"(a,i3,a)") " Error: Invalid orbital selection for fragment",f1,"!"; deallocate(s1); cycle; end if
    call parse_frag_orbsel(str2,frag(f2)%s(sp)%idxH,frag(f2)%s(sp)%idxL,frag(f2)%s(sp)%norb,s2,m2,istat)
    if (istat/=0) then; write(*,"(a,i3,a)") " Error: Invalid orbital selection for fragment",f2,"!"; deallocate(s1,s2); cycle; end if

    write(*,*)
    if (nspin==2) then
        if (sp==1) write(*,"(a)") " [Alpha spin]"
        if (sp==2) write(*,"(a)") " [Beta spin]"
    end if
    allocate(Hsub(m1+m2,m1+m2),Ssub(m1+m2,m1+m2),Heff(m1+m2,m1+m2),Xsub(m1+m2,m1+m2),sv(min(m1,m2)))
    call build_subspace_HS(f1,f2,sp,s1,m1,s2,m2,Hsub,Ssub)
    call eval_lowdin_subspace(Hsub,Ssub,m1,m2,Heff,Xsub,sv,Jeff12,Jeff21,Jrss,istat)
    if (istat/=0) then
        write(*,"(a)") " Error: Lowdin orthogonalization failed (linearly dependent orbitals)."
    else if (m1==1.and.m2==1) then
        call print_one_pair(f1,f2,sp,s1(1),s2(1),Hsub,Ssub,Heff)
    else
        call print_subspace_report(f1,f2,sp,s1,m1,s2,m2,Heff,sv,Jeff12,Jeff21,Jrss)
    end if
    deallocate(Hsub,Ssub,Heff,Xsub,sv,s1,s2)
end do
end subroutine post_custom_coupling

subroutine post_frontier_matrix()
integer :: f1,f2,sp,kwin,i,j,a1,a2,b1,b2,nr,nc,istat
real*8 :: H2(2,2),S2(2,2),Heff2(2,2),X2(2,2),sv1(1),Jeff12,Jeff21,Jrss
real*8,allocatable :: Jmat(:,:)

call ask_frag_pair(f1,f2,istat)
if (istat/=0) return
write(*,"(a)") " Orbitals below HOMO / above LUMO to show (ENTER for default 2, H-2~L+2):"
read(*,"(a)") c200tmp; c200tmp=adjustl(c200tmp)
kwin=2
if (len_trim(c200tmp)>0) then
    read(c200tmp,*,iostat=istat) kwin
    if (istat/=0.or.kwin<0) kwin=2
end if

do sp=1,nspin
    a1=max(1,frag(f1)%s(sp)%idxH-kwin); a2=min(frag(f1)%s(sp)%norb,max(frag(f1)%s(sp)%idxL,frag(f1)%s(sp)%idxH+1)+kwin)
    b1=max(1,frag(f2)%s(sp)%idxH-kwin); b2=min(frag(f2)%s(sp)%norb,max(frag(f2)%s(sp)%idxL,frag(f2)%s(sp)%idxH+1)+kwin)
    nr=a2-a1+1; nc=b2-b1+1
    if (nr<=0.or.nc<=0) cycle
    allocate(Jmat(nr,nc)); Jmat=0D0
    do i=1,nr
        do j=1,nc
            call build_subspace_HS(f1,f2,sp,[a1+i-1],1,[b1+j-1],1,H2,S2)
            call eval_lowdin_subspace(H2,S2,1,1,Heff2,X2,sv1,Jeff12,Jeff21,Jrss,istat)
            if (istat==0) Jmat(i,j)=abs(Heff2(1,2))*au2meV
        end do
    end do
    write(*,*)
    if (nspin==1) then
        write(*,"(' Pairwise |J_eff| matrix [meV] (rows: Frag',i2,', cols: Frag',i2,'):')") f1,f2
    else if (sp==1) then
        write(*,"(' Pairwise |J_eff| matrix [meV] [Alpha] (rows: Frag',i2,', cols: Frag',i2,'):')") f1,f2
    else
        write(*,"(' Pairwise |J_eff| matrix [meV] [Beta] (rows: Frag',i2,', cols: Frag',i2,'):')") f1,f2
    end if
    write(*,"(11x,100(i5,1x,a4))") (b1+j-1,orb_rel_label(b1+j-1,frag(f2)%s(sp)%idxH,frag(f2)%s(sp)%idxL),j=1,nc)
    do i=1,nr
        write(*,"(i5,1x,a4,1x,100f10.3)") a1+i-1,orb_rel_label(a1+i-1,frag(f1)%s(sp)%idxH,frag(f1)%s(sp)%idxL), &
            (Jmat(i,j),j=1,nc)
    end do
    deallocate(Jmat)
end do
end subroutine post_frontier_matrix

! Export orthogonalized POD2L diabatic orbitals to POD2L_diab.mwfn (istat=2 if loaded into Multiwfn)
subroutine post_export_pod2l_mwfn(istat)
integer,intent(out) :: istat
integer :: f1,f2,sp,ichoice,iact,m1,m2,ntot,k,ierr_sub,wfntype_bak,nmo_bak,nind_bak
real*8 :: na_bak,nb_bak,ne_bak,Jeff12,Jeff21,Jrss
integer,allocatable :: s1(:),s2(:),MOtype_bak(:)
real*8,allocatable :: Hsub(:,:),Ssub(:,:),Heff(:,:),Xsub(:,:),sv(:),C_raw(:,:),C_orth(:,:)
real*8,allocatable :: COa_bak(:,:),MOene_bak(:),MOocc_bak(:)
character(len=4),allocatable :: MOsym_bak(:)
character(len=200) :: str1,str2
character(len=4) :: lab1,lab2
logical :: had_MOsym

istat=0
call ask_frag_pair(f1,f2,istat)
if (istat/=0) return
sp=1
if (nspin==2) then
    write(*,*) "Choose spin channel to export:  1=Alpha,  2=Beta"
    read(*,*) sp
    if (sp/=1.and.sp/=2) return
end if
write(*,"(a)") " Select POD2L diabatic orbitals to orthogonalize and export:"
write(*,"(a)") " 0 Cancel"
write(*,"(a)") " 1 HOMO diabatic orbitals (hole transfer; includes degenerate subspace)"
write(*,"(a)") " 2 LUMO diabatic orbitals (electron transfer; includes degenerate subspace)"
write(*,"(a)") " 3 Custom specified orbital(s) / subspace"
read(*,*) ichoice
if (ichoice==1) then
    if (frag(f1)%s(sp)%idxH<=0.or.frag(f2)%s(sp)%idxH<=0) then; write(*,*) "Error: HOMO unavailable!"; return; end if
    call find_deg_subspace(f1,sp,frag(f1)%s(sp)%idxH,.true.,s1,m1)
    call find_deg_subspace(f2,sp,frag(f2)%s(sp)%idxH,.true.,s2,m2)
else if (ichoice==2) then
    if (frag(f1)%s(sp)%idxL<=0.or.frag(f2)%s(sp)%idxL<=0) then; write(*,*) "Error: LUMO unavailable!"; return; end if
    call find_deg_subspace(f1,sp,frag(f1)%s(sp)%idxL,.false.,s1,m1)
    call find_deg_subspace(f2,sp,frag(f2)%s(sp)%idxL,.false.,s2,m2)
else if (ichoice==3) then
    write(*,"(a,i3,a)") " Input orbital(s) of fragment",f1,' (e.g. "h", "l", "h-1:h", "21"):'
    read(*,"(a)") str1
    call parse_frag_orbsel(str1,frag(f1)%s(sp)%idxH,frag(f1)%s(sp)%idxL,frag(f1)%s(sp)%norb,s1,m1,ierr_sub)
    if (ierr_sub/=0) then; write(*,*) "Error: Invalid orbital selection!"; deallocate(s1); return; end if
    write(*,"(a,i3,a)") " Input orbital(s) of fragment",f2,' (e.g. "h", "l", "h-1:h", "21"):'
    read(*,"(a)") str2
    call parse_frag_orbsel(str2,frag(f2)%s(sp)%idxH,frag(f2)%s(sp)%idxL,frag(f2)%s(sp)%norb,s2,m2,ierr_sub)
    if (ierr_sub/=0) then; write(*,*) "Error: Invalid orbital selection!"; deallocate(s1,s2); return; end if
else
    return
end if

ntot=m1+m2
allocate(Hsub(ntot,ntot),Ssub(ntot,ntot),Heff(ntot,ntot),Xsub(ntot,ntot),sv(min(m1,m2)))
call build_subspace_HS(f1,f2,sp,s1,m1,s2,m2,Hsub,Ssub)
call eval_lowdin_subspace(Hsub,Ssub,m1,m2,Heff,Xsub,sv,Jeff12,Jeff21,Jrss,ierr_sub)
if (ierr_sub/=0) then
    write(*,*) "Error: Lowdin orthogonalization failed!"
    deallocate(Hsub,Ssub,Heff,Xsub,sv,s1,s2); return
end if

allocate(C_raw(nbasis_D,ntot),C_orth(nbasis_D,ntot))
C_raw=0D0
C_raw(frag(f1)%bas,1:m1)=frag(f1)%s(sp)%cloc(:,s1)
C_raw(frag(f2)%bas,m1+1:ntot)=frag(f2)%s(sp)%cloc(:,s2)
call dgemm('N','N',nbasis_D,ntot,ntot,1D0,C_raw,nbasis_D,Xsub,ntot,0D0,C_orth,nbasis_D)

write(*,*)
write(*,"(a)") " 0 Cancel"
write(*,"(a)") " 1 Export to POD2L_diab.mwfn and load into Multiwfn for visualization"
write(*,"(a)") " 2 Export to POD2L_diab.mwfn only (stay in current menu)"
read(*,*) iact
if (iact/=1.and.iact/=2) then
    deallocate(Hsub,Ssub,Heff,Xsub,sv,s1,s2,C_raw,C_orth); return
end if

wfntype_bak=wfntype; nmo_bak=nmo; nind_bak=nindbasis
na_bak=naelec; nb_bak=nbelec; ne_bak=nelec
call move_alloc(CObasa,COa_bak); call move_alloc(MOene,MOene_bak)
call move_alloc(MOocc,MOocc_bak); call move_alloc(MOtype,MOtype_bak)
had_MOsym=allocated(MOsym); if (had_MOsym) call move_alloc(MOsym,MOsym_bak)

wfntype=3; nmo=ntot; nindbasis=ntot
naelec=dble(ntot)/2D0; nbelec=dble(ntot)/2D0; nelec=dble(ntot)
allocate(CObasa(nbasis_D,ntot),MOene(ntot),MOocc(ntot),MOtype(ntot),MOsym(ntot))
CObasa=C_orth; MOene=0D0; MOocc=0D0; MOtype=0; MOsym="?"
write(lab1,"('F',i0)") f1; write(lab2,"('F',i0)") f2
do k=1,ntot
    MOene(k)=Heff(k,k); MOocc(k)=1D0
    if (k<=m1) then; MOsym(k)=lab1; else; MOsym(k)=lab2; end if
end do
call outmwfn("POD2L_diab.mwfn",10,0)

write(*,"(/,a)") " Exported orthogonalized POD2L diabatic orbitals to POD2L_diab.mwfn:"
do k=1,m1
    write(*,"('   Orbital',i4,': POD2L Frag',i3,' orb',i5,' (',a,')   e_eff =',f11.4,' eV')") &
        k,f1,s1(k),trim(orb_rel_label(s1(k),frag(f1)%s(sp)%idxH,frag(f1)%s(sp)%idxL)),Heff(k,k)*au2eV
end do
do k=1,m2
    write(*,"('   Orbital',i4,': POD2L Frag',i3,' orb',i5,' (',a,')   e_eff =',f11.4,' eV')") &
        m1+k,f2,s2(k),trim(orb_rel_label(s2(k),frag(f2)%s(sp)%idxH,frag(f2)%s(sp)%idxL)),Heff(m1+k,m1+k)*au2eV
end do

if (iact==1) then
    deallocate(COa_bak,MOene_bak,MOocc_bak,MOtype_bak)
    if (had_MOsym) deallocate(MOsym_bak)
    call dealloall(0)
    call readinfile("POD2L_diab.mwfn",1)
    filename="POD2L_diab.mwfn"
    write(*,"(a)") " POD2L_diab.mwfn loaded! Visualize orbitals via main function 0."
    istat=2
else
    deallocate(CObasa,MOene,MOocc,MOtype,MOsym)
    wfntype=wfntype_bak; nmo=nmo_bak; nindbasis=nind_bak
    naelec=na_bak; nbelec=nb_bak; nelec=ne_bak
    call move_alloc(COa_bak,CObasa); call move_alloc(MOene_bak,MOene)
    call move_alloc(MOocc_bak,MOocc); call move_alloc(MOtype_bak,MOtype)
    if (had_MOsym) call move_alloc(MOsym_bak,MOsym)
end if
deallocate(Hsub,Ssub,Heff,Xsub,sv,s1,s2,C_raw,C_orth)
end subroutine post_export_pod2l_mwfn

end subroutine calc_transfer_integral
