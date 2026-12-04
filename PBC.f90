!!-------- Show cell information
subroutine showcellinfo
use defvar
implicit real*8 (a-h,o-z)
character c200tmp*200
real*8 rcellv1(3),rcellv2(3),rcellv3(3)

if (ifPBC>0) then
	write(*,*)
    write(*,*) "Cell information"
    write(*,*) "In Bohr:"
    write(*,"(' Cell vector 1,  X=',f11.5,'  Y=',f11.5,'  Z=',f11.5,'  Norm:',f11.5)") cellv1,dsqrt(sum(cellv1**2))
    if (ifPBC>1) then
        write(*,"(' Cell vector 2,  X=',f11.5,'  Y=',f11.5,'  Z=',f11.5,'  Norm:',f11.5)") cellv2,dsqrt(sum(cellv2**2))
        if (ifPBC>2) then
            write(*,"(' Cell vector 3,  X=',f11.5,'  Y=',f11.5,'  Z=',f11.5,'  Norm:',f11.5)") cellv3,dsqrt(sum(cellv3**2))
        end if
    end if
    write(*,*) "In Angstrom:"
    write(*,"(' Cell vector 1,  X=',f11.5,'  Y=',f11.5,'  Z=',f11.5,'  Norm:',f11.5)") cellv1*b2a,dsqrt(sum(cellv1**2))*b2a
    if (ifPBC>1) then
        write(*,"(' Cell vector 2,  X=',f11.5,'  Y=',f11.5,'  Z=',f11.5,'  Norm:',f11.5)") cellv2*b2a,dsqrt(sum(cellv2**2))*b2a
        if (ifPBC>2) then
            write(*,"(' Cell vector 3,  X=',f11.5,'  Y=',f11.5,'  Z=',f11.5,'  Norm:',f11.5)") cellv3*b2a,dsqrt(sum(cellv3**2))*b2a
        end if
    end if
    if (ifPBC==3) then
        call getrcellvec(rcellv1,rcellv2,rcellv3)
        write(*,*) "Reciprocal vectors in Angstrom^-1:"
        write(*,"(' Vector 1,  X=',f11.5,'  Y=',f11.5,'  Z=',f11.5,'  Norm:',f11.5)") rcellv1/b2a,dsqrt(sum(rcellv1**2))/b2a
        write(*,"(' Vector 2,  X=',f11.5,'  Y=',f11.5,'  Z=',f11.5,'  Norm:',f11.5)") rcellv2/b2a,dsqrt(sum(rcellv2**2))/b2a
        write(*,"(' Vector 3,  X=',f11.5,'  Y=',f11.5,'  Z=',f11.5,'  Norm:',f11.5)") rcellv3/b2a,dsqrt(sum(rcellv3**2))/b2a
    end if
    if (ifPBC==3) then
        call getcellabc(asize,bsize,csize,alpha,beta,gamma)
        write(*,"(' Cell angles:  Alpha=',f9.4,'  Beta=',f9.4,'  Gamma=',f9.4,' degree')") alpha,beta,gamma
        call calc_cellvol(cellvol)
        call calc_vecarea(cellv1*b2a,cellv2*b2a,area)
        write(*,"(' Area between a and b:',f12.4,' Angstrom^2')") area
        call calc_vecarea(cellv2*b2a,cellv3*b2a,area)
        write(*,"(' Area between b and c:',f12.4,' Angstrom^2')") area
        call calc_vecarea(cellv1*b2a,cellv3*b2a,area)
        write(*,"(' Area between a and c:',f12.4,' Angstrom^2')") area
        write(*,"(' Cell volume:',f16.4,' Bohr^3    (',f16.4,' Angstrom^3 )')") cellvol,cellvol*b2a**3
        dens=sum(atmwei(a%index))*amu2kg*1000  /(cellvol*b2a**3/1D24)
        write(*,"(' Density:',f10.5,' g/cm^3    (',f10.3,' kg/m^3 )')") dens,dens*1000
        write(*,*)
        write(c200tmp,"(a,3f10.5,3f8.3,a)") "pbc set {",asize,bsize,csize,alpha,beta,gamma," } -all"
        write(*,"(a,/,1x,a)") " Command of showing box in VMD program: (then run ""pbc box"")",trim(c200tmp)
        write(*,*)
        do idx=1,8
            call cellvertex(idx,vertx,verty,vertz)
            write(*,"(' Vertex',i2,' of the cell:',3f10.4,' Bohr')") idx,vertx,verty,vertz
        end do
    end if
end if
end subroutine

    
    
!!!------ Initialize some PBC information and settings. After using this, periodic code will be fully compatible with any case
subroutine init_PBC
use defvar
use util
ifdoPBCx=ifdoPBCx_in
ifdoPBCy=ifdoPBCy_in
ifdoPBCz=ifdoPBCz_in
PBCnx=PBCnx_in
PBCny=PBCny_in
PBCnz=PBCnz_in
!Force some directions do not consider periodicity
if (ifPBC==0) then !Isolated system
    ifdoPBCx=0
    ifdoPBCy=0
    ifdoPBCz=0
else if (ifPBC==1) then !1D system
    ifdoPBCy=0
    ifdoPBCz=0
    !Set temporary cellv2 and cellv3 orthogonal to v1, otherwise fractional coordinate cannot be generated from Cartesian coordinate
    call vecprod(cellv1(1),cellv1(2),cellv1(3),5D0,7D0,-4D0,cellv2(1),cellv2(2),cellv2(3)) !(5,7,-4) is an arbitrarily selected vector
    call vecprod(cellv1(1),cellv1(2),cellv1(3),cellv2(1),cellv2(2),cellv2(3),cellv3(1),cellv3(2),cellv3(3))
    cellv2=cellv2/dsqrt(sum(cellv2**2))
    cellv3=cellv3/dsqrt(sum(cellv3**2))
else if (ifPBC==2) then !2D system
    ifdoPBCz=0
    !Set temporary cellv3 orthogonal to v1 and v2, otherwise fractional coordinate cannot be generated from Cartesian coordinate
    call vecprod(cellv1(1),cellv1(2),cellv1(3),cellv2(1),cellv2(2),cellv2(3),cellv3(1),cellv3(2),cellv3(3))
    cellv3=cellv3/dsqrt(sum(cellv3**2))
end if
!When PBC is not considered in a direction, PBCnx/y/z should be set to 0 to avoid consider neighbouring cells in corresponding direction
if (ifdoPBCx==0) PBCnx=0
if (ifdoPBCy==0) PBCny=0
if (ifdoPBCz==0) PBCnz=0
end subroutine



!!!------ Convert fractional coordinates to Cartesian coordinates
subroutine fract2Cart(fract,Cart)
use defvar
real*8 fract(3),Cart(3),Amat(3,3),Fcoord(3,1),rcoord(3,1)
Fcoord(:,1)=fract(:)
Amat(:,1)=cellv1(:)
Amat(:,2)=cellv2(:)
Amat(:,3)=cellv3(:)
rcoord=matmul(Amat,Fcoord) !New xyz coordinate
Cart(:)=rcoord(:,1)
end subroutine



!!!------ Convert Cartesian coordinates to fractional coordinates
subroutine Cart2fract(Cart,fract)
use defvar
use util
real*8 Cart(3),fract(3),Amat(3,3),Bmat(3,3),Fcoord(3,1),rcoord(3,1)
rcoord(:,1)=Cart(:)
Amat(:,1)=cellv1(:)
Amat(:,2)=cellv2(:)
Amat(:,3)=cellv3(:)
Bmat=invmat_3x3(Amat)
Fcoord=matmul(Bmat,rcoord)
fract(:)=Fcoord(:,1)
end subroutine


    
!!!------ If the inputted Cartesian coordinate is out of cell, move it to proper position in cell according to PBC
!See Ian Bush's reply in https://scicomp.stackexchange.com/questions/20165/periodic-boundary-conditions-for-triclinic-box for algorithm
subroutine move_to_cell(xyzin,xyzout)
use defvar
use util
real*8 xyzin(3),xyzout(3),Amat(3,3),Bmat(3,3),Fcoord(3,1),rcoord(3,1)
rcoord(:,1)=xyzin(:)
Amat(:,1)=cellv1(:)
Amat(:,2)=cellv2(:)
Amat(:,3)=cellv3(:)
Bmat=invmat_3x3(Amat)
!Get fractional coordinate
Fcoord=matmul(Bmat,rcoord)
!Move to central cell
if (ifdoPBCx==1) Fcoord(1,1)=Fcoord(1,1)-floor(Fcoord(1,1))
if (ifdoPBCy==1) Fcoord(2,1)=Fcoord(2,1)-floor(Fcoord(2,1))
if (ifdoPBCz==1) Fcoord(3,1)=Fcoord(3,1)-floor(Fcoord(3,1))
!New xyz coordinte
rcoord=matmul(Amat,Fcoord)
xyzout(:)=rcoord(:,1)
end subroutine


!!!------- The same as move_to_cell, but input x,y,z component, then they will be updated
subroutine move_to_cell_scalar(xin,yin,zin)
real*8 xin,yin,zin,xyzin(3),xyzout(3)
xyzin(1)=xin
xyzin(2)=yin
xyzin(3)=zin
call move_to_cell(xyzin,xyzout)
xin=xyzout(1)
yin=xyzout(2)
zin=xyzout(3)
end subroutine



!!!------ Input X,Y,Z of a point, get index of the cell containing this point
subroutine getpointcell(x,y,z,icell,jcell,kcell)
use defvar
use util
real*8 x,y,z,vec(3),Amat(3,3),Bmat(3,3),Fcoord(3,1),rcoord(3,1),tmpvec(3)
integer icell,jcell,kcell
if (ifPBC==0) then
    icell=0
    jcell=0
    kcell=0
    return
end if
vec(1)=x
vec(2)=y
vec(3)=z
rcoord(:,1)=vec(:)
Amat(:,1)=cellv1(:)
Amat(:,2)=cellv2(:)
Amat(:,3)=cellv3(:)
call invmatsub_3x3(Amat,Bmat)
Fcoord=matmul(Bmat,rcoord) !Get fractional coordinate
icell=0;jcell=0;kcell=0
if (ifdoPBCx==1) icell=floor(Fcoord(1,1))
if (ifdoPBCy==1) jcell=floor(Fcoord(2,1))
if (ifdoPBCz==1) kcell=floor(Fcoord(3,1))
end subroutine



!!!-------- Input xyz of points A and B, return coordinate of B closest to point A according to PBC (xyzB2)
subroutine nearest_mirror(xyzA,xyzB,xyzB2)
use defvar
real*8 xyzA(3),xyzB(3),xyztmp(3),xyzB2(3),tvec(3),dist2tmp
dist2min=999999D0
do icell=-ifdoPBCx,ifdoPBCx
    do jcell=-ifdoPBCy,ifdoPBCy
        do kcell=-ifdoPBCz,ifdoPBCz
            call tvec_PBC(icell,jcell,kcell,tvec)
            xyztmp=xyzB+tvec
            dist2tmp=sum((xyzA-xyztmp)**2)
            if (dist2tmp<dist2min) then
                dist2min=dist2tmp
                xyzB2=xyztmp
            end if
        end do
    end do
end do
end subroutine



!!!-------- Input indices of atoms A and B, return their nearest distance, and coordinate of B closest to A
!For isolated system, the B closest to A is still the inputted B
subroutine nearest_atmdistxyz(iatm,jatm,dist,atmx,atmy,atmz)
use defvar
integer iatm,jatm
real*8 dist,atmx,atmy,atmz
real*8 xyzA(3),xyzB(3),xyzB2(3)
xyzA(1)=a(iatm)%x
xyzA(2)=a(iatm)%y
xyzA(3)=a(iatm)%z
xyzB(1)=a(jatm)%x
xyzB(2)=a(jatm)%y
xyzB(3)=a(jatm)%z
if (ifPBC==0) then
    atmx=xyzB(1)
    atmy=xyzB(2)
    atmz=xyzB(3)
    dist=dsqrt(sum((xyzA-xyzB)**2))
else
    call nearest_mirror(xyzA,xyzB,xyzB2)
    atmx=xyzB2(1)
    atmy=xyzB2(2)
    atmz=xyzB2(3)
    dist=dsqrt(sum((xyzA-xyzB2)**2))
end if
end subroutine



!!!-------- Input xyz of points A and B, return their nearest distance according to PBC
subroutine nearest_dist(xyzA,xyzB,dist)
real*8 xyzA(3),xyzB(3),xyzB2(3),dist
call nearest_mirror(xyzA,xyzB,xyzB2)
dist=dsqrt(sum((xyzA-xyzB2)**2))
end subroutine
!!!-------- The same as above, but return vector A->B
subroutine nearest_distvec(xyzA,xyzB,distvec)
real*8 xyzA(3),xyzB(3),xyzB2(3),distvec(3)
call nearest_mirror(xyzA,xyzB,xyzB2)
distvec(:)=xyzB2(:)-xyzA(:)
end subroutine



!!!----------- Input number of translation times in various directions, return translation vector
subroutine tvec_PBC(icell,jcell,kcell,tvec)
use defvar
integer icell,jcell,kcell
real*8 tvec(3)
tvec(1)=icell*cellv1(1)+jcell*cellv2(1)+kcell*cellv3(1)
tvec(2)=icell*cellv1(2)+jcell*cellv2(2)+kcell*cellv3(2)
tvec(3)=icell*cellv1(3)+jcell*cellv2(3)+kcell*cellv3(3)
end subroutine



!!!----- Return coordinate of specific vertex of the cell
!idx is the index of following map
!    5-------8
!   /|      /|
!  6-+-----7 |
!  | |     | |
!  | 1-----+-4
!  |/      |/
!  2-------3
!
!   Z
!   |
!   0---Y    
!  / 
! X
subroutine cellvertex(idx,vertx,verty,vertz)
use defvar
integer idx
real*8 vertx,verty,vertz,v1tmp(3),v2tmp(3),v3tmp(3)
if (idx==1) then
    icell=0;jcell=0;kcell=0
else if (idx==2) then
    icell=1;jcell=0;kcell=0
else if (idx==3) then
    icell=1;jcell=1;kcell=0
else if (idx==4) then
    icell=0;jcell=1;kcell=0
else if (idx==5) then
    icell=0;jcell=0;kcell=1
else if (idx==6) then
    icell=1;jcell=0;kcell=1
else if (idx==7) then
    icell=1;jcell=1;kcell=1
else if (idx==8) then
    icell=0;jcell=1;kcell=1
end if
v1tmp=0
v2tmp=0
v3tmp=0
if (ifdoPBCx==1) v1tmp=cellv1
if (ifdoPBCy==1) v2tmp=cellv2
if (ifdoPBCz==1) v3tmp=cellv3
vertx=icell*v1tmp(1)+jcell*v2tmp(1)+kcell*v3tmp(1)
verty=icell*v1tmp(2)+jcell*v2tmp(2)+kcell*v3tmp(2)
vertz=icell*v1tmp(3)+jcell*v2tmp(3)+kcell*v3tmp(3)
end subroutine

!!----- Wrapper of cellvertex, input two vertex indices return two sets of coordinates
subroutine cellvertex2(idx,jdx,vert1x,vert1y,vert1z,vert2x,vert2y,vert2z)
integer idx,jdx
real*8 vert1x,vert1y,vert1z,vert2x,vert2y,vert2z
call cellvertex(idx,vert1x,vert1y,vert1z)
call cellvertex(jdx,vert2x,vert2y,vert2z)
end subroutine



!!!------- Return max x,y,z of all cell vertices
subroutine cellmaxxyz(xmax,ymax,zmax)
use defvar
implicit real*8 (a-h,o-z)
real*8 xmax,ymax,zmax
xmax=-999
ymax=-999
zmax=-999
do idx=1,8
    call cellvertex(idx,vertx,verty,vertz)
    if (vertx>xmax) xmax=vertx
    if (verty>ymax) ymax=verty
    if (vertz>zmax) zmax=vertz
end do
end subroutine


!!!------- Return mix x,y,z of all cell vertices
subroutine cellminxyz(xmin,ymin,zmin)
use defvar
implicit real*8 (a-h,o-z)
real*8 xmin,ymin,zmin
xmin=999
ymin=999
zmin=999
do idx=1,8
    call cellvertex(idx,vertx,verty,vertz)
    if (vertx<xmin) xmin=vertx
    if (verty<ymin) ymin=verty
    if (vertz<zmin) zmin=vertz
end do
end subroutine


!!!------- Return size of x,y,z of current box
subroutine cellxyzsize(xsize,ysize,zsize)
implicit real*8 (a-h,o-z)
real*8 xsize,ysize,zsize
call cellminxyz(xmin,ymin,zmin)
call cellmaxxyz(xmax,ymax,zmax)
xsize=xmax-xmin
ysize=ymax-ymin
zsize=zmax-zmin
end subroutine



!!!----- Return cell volume according to cell information
subroutine calc_cellvol(cellvol)
use defvar
use util
implicit real*8 (a-h,o-z)
real*8 cellvol,vec(3),mat(3,3)
!V=|a.(bxc)|
call vecprod(cellv2(1),cellv2(2),cellv2(3),cellv3(1),cellv3(2),cellv3(3),vec(1),vec(2),vec(3))
cellvol=abs(sum(cellv1(:)*vec(:)))
!Another way to solve
!mat(:,1)=cellv1(:)
!mat(:,2)=cellv2(:)
!mat(:,3)=cellv3(:)
!cellvol=abs(detmat(mat))
end subroutine



!!---------- Input two vectors, return area     
subroutine calc_vecarea(vec1,vec2,area)
implicit real*8 (a-h,o-z)
real*8 vec1(3),vec2(3),area
vec2norm=dsqrt(sum(vec2**2))
tmp=sum(vec1*(vec2/vec2norm)) !Length of vec1 along vector 2
tmp2=dsqrt(sum(vec1**2)-tmp**2) !Length of vec1 perpendicular to vector 2
area=tmp2*vec2norm
end subroutine



!!!------ Calculate cell vectors cellv1/2/3 based on inputted a,b,c (in Bohr) and alpha,beta,gamma (in degree), reference: http://gisaxs.com/index.php/Unit_cell
subroutine abc2cellv(asize,bsize,csize,alpha,beta,gamma)
use defvar
implicit real*8 (a-h,o-z)
real*8 asize,bsize,csize,alpha,beta,gamma
alpha=alpha/180*pi
beta=beta/180*pi
gamma=gamma/180*pi
cellv1(1)=asize
cellv1(2)=0
cellv1(3)=0
cellv2(1)=bsize*cos(gamma)
cellv2(2)=bsize*sin(gamma)
cellv2(3)=0
cellv3(1)=csize*cos(beta)
cellv3(2)=csize*(cos(alpha)-cos(beta)*cos(gamma))/sin(gamma)
cellv3(3)=csize*dsqrt( 1 - cos(beta)**2 - ((cos(alpha)-cos(beta)*cos(gamma))/sin(gamma))**2 )
end subroutine



!!!------ Return a,b,c (in Angstrom!) and alpha,beta,gamma based on current cell information
subroutine getcellabc(asize,bsize,csize,alpha,beta,gamma)
use defvar
use util
implicit real*8 (a-h,o-z)
real*8 asize,bsize,csize,alpha,beta,gamma
asize=dsqrt(sum(cellv1**2))*b2a
bsize=dsqrt(sum(cellv2**2))*b2a
csize=dsqrt(sum(cellv3**2))*b2a
alpha=vecang(cellv2(1),cellv2(2),cellv2(3),cellv3(1),cellv3(2),cellv3(3))
beta =vecang(cellv1(1),cellv1(2),cellv1(3),cellv3(1),cellv3(2),cellv3(3))
gamma=vecang(cellv1(1),cellv1(2),cellv1(3),cellv2(1),cellv2(2),cellv2(3))
end subroutine



!!!------- Get reciprocal vectors
subroutine getrcellvec(rcellv1,rcellv2,rcellv3)
use defvar
use util
implicit real*8 (a-h,o-z)
real*8 rcellv1(3),rcellv2(3),rcellv3(3)
call calc_cellvol(cellvol)
call vecprod(cellv2(1),cellv2(2),cellv2(3),cellv3(1),cellv3(2),cellv3(3),rcellv1(1),rcellv1(2),rcellv1(3))
call vecprod(cellv1(1),cellv1(2),cellv1(3),cellv3(1),cellv3(2),cellv3(3),rcellv2(1),rcellv2(2),rcellv2(3))
call vecprod(cellv1(1),cellv1(2),cellv1(3),cellv2(1),cellv2(2),cellv2(3),rcellv3(1),rcellv3(2),rcellv3(3))
rcellv1=rcellv1*2*pi/cellvol
rcellv2=rcellv2*2*pi/cellvol
rcellv3=rcellv3*2*pi/cellvol
end subroutine



!!!--------- Make molecule truncated by box whole, called by subroutine geom_operation
subroutine makemolwhole
use defvar
use util
implicit real*8 (a-h,o-z)
integer fraglist(ncenter,ncenter) !fraglist(1:frgnatm(ifrag),ifrag) is indices of atoms in fragment ifrag
integer fraglist_old(ncenter,ncenter)
integer frgnatm(ncenter)
integer nfrag !Total number of fragments
integer iffrag(ncenter),intarr(ncenter)
real*8 tvec(3)
write(*,*)
write(*,*) "Please wait..."
!Construct fragments
intarr=1
iatm=1
nfrag=0
frgnatm(:)=0
do while(.true.)
    call getfragatoms(iatm,iffrag)
    nfrag=nfrag+1
    do jatm=1,ncenter
        if (iffrag(jatm)==1) then
            frgnatm(nfrag)=frgnatm(nfrag)+1
            fraglist(frgnatm(nfrag),nfrag)=jatm
            intarr(jatm)=0
        end if
    end do
    if (all(intarr==0)) exit
    do iatm=1,ncenter
        if (intarr(iatm)==1) exit
    end do
end do

!Sort fragments from small to large number of members
forall(i=1:nfrag) intarr(i)=i
call sorti4(frgnatm(1:nfrag),list=intarr)
fraglist_old=fraglist
do ifrag=1,nfrag
    fraglist(:,ifrag)=fraglist_old(:,intarr(ifrag))
end do
!do ifrag=1,nfrag
!    write(*,"(' Fragment',i5,':')") ifrag
!    write(*,"(15i5)") fraglist(1:frgnatm(ifrag),ifrag)
!end do

!Move fragments if new bond can be detected to other atoms
ncombine=0
combinefrag: do while(.true.)
    do ifrag=1,nfrag
        if (frgnatm(ifrag)==0) cycle !This fragment has been combined to another
        !write(*,"(' Testing fragment',i5)") ifrag
        imove=0
        testfrag: do icell=-1,1
            do jcell=-1,1
                do kcell=-1,1
                    if (icell==0.and.jcell==0.and.kcell==0) cycle
                    call tvec_PBC(icell,jcell,kcell,tvec)
                    do idx=1,frgnatm(ifrag)
                        iatm=fraglist(idx,ifrag)
                        do jfrag=1,nfrag
                            if (jfrag==ifrag) cycle
                            if (frgnatm(jfrag)==0) cycle !This fragment has been combined to another
                            do jdx=1,frgnatm(jfrag)
                                jatm=fraglist(jdx,jfrag)
                                dist=dsqrt((a(iatm)%x+tvec(1)-a(jatm)%x)**2+(a(iatm)%y+tvec(2)-a(jatm)%y)**2+(a(iatm)%z+tvec(3)-a(jatm)%z)**2)
                                if (dist < bondcrit*(covr(a(iatm)%index)+covr(a(jatm)%index))) then
                                    imove=1
                                    exit testfrag
                                end if
                            end do
                        end do
                    end do
                end do
            end do
        end do testfrag
        if (imove==1) then
            !write(*,"(' Moving fragment',i5,' by X/Y/Z:',3f10.4,' Bohr')") ifrag,tvec
            a(fraglist(1:frgnatm(ifrag),ifrag))%x=a(fraglist(1:frgnatm(ifrag),ifrag))%x+tvec(1)
            a(fraglist(1:frgnatm(ifrag),ifrag))%y=a(fraglist(1:frgnatm(ifrag),ifrag))%y+tvec(2)
            a(fraglist(1:frgnatm(ifrag),ifrag))%z=a(fraglist(1:frgnatm(ifrag),ifrag))%z+tvec(3)
            !write(*,"(' Combining fragment',i5,' and',i5)") ifrag,jfrag
            fraglist( frgnatm(jfrag)+1:frgnatm(jfrag)+frgnatm(ifrag) , jfrag ) = fraglist(1:frgnatm(ifrag),ifrag)
            frgnatm(jfrag)=frgnatm(jfrag)+frgnatm(ifrag)
            frgnatm(ifrag)=0
            ncombine=ncombine+1
            cycle combinefrag
        end if
    end do
    if (ifrag==nfrag+1) exit
end do combinefrag
if (allocated(connmat)) deallocate(connmat) !getfragatoms generated connmat, while after changing order, the relationship is no longer valid
write(*,"(a,i7)") " Done! Number of combinations performed:",ncombine
end subroutine




!!!--------- Construct global array a_tmp, which contains real atoms and replicated boundary atoms
!ncenter_tmp is returned variable containing number of all atoms including the replicated boundary ones
subroutine construct_atmp_withbound(ncenter_tmp)
use defvar
implicit real*8 (a-h,o-z)
real*8 Cart(3),fract(3),ftest(3)
integer ncenter_tmp

call getcellabc(asize,bsize,csize,alpha,beta,gamma)
devthres=1D-2 !If distance to cell boundary is less than 0.01 Bohr, then it will be regarded as boundary atom
fdeva=devthres/asize
fdevb=devthres/bsize
fdevc=devthres/csize

!itime=1: Test how many atoms to be added, =2: Actual constract a_tmp
do itime=1,2
    nadd=0
    do iatm=1,ncenter
        Cart(1)=a(iatm)%x
        Cart(2)=a(iatm)%y
        Cart(3)=a(iatm)%z
        call Cart2fract(Cart,fract)
        xdiff=asize*abs(fract(1)-nint(fract(1)))
        ydiff=bsize*abs(fract(2)-nint(fract(2)))
        zdiff=csize*abs(fract(3)-nint(fract(3)))
        if (xdiff<devthres.or.ydiff<devthres.or.zdiff<devthres) then !Existing boundary atom is at least very close to one of cell walls
            !Try to replicate the existing boundary atom to all possible neighbouring mirror sites
            do ix=-1,1
                do iy=-1,1
                    do iz=-1,1
                        if (ix==0.and.iy==0.and.iz==0) cycle
                        ftest(1)=fract(1)+ix
                        ftest(2)=fract(2)+iy
                        ftest(3)=fract(3)+iz
                        !Mirror boundary must be within or quasi within current cell
                        if (ftest(1)>-fdeva.and.ftest(1)<1+fdeva.and.ftest(2)>-fdevb.and.ftest(2)<1+fdevb.and.ftest(3)>-fdevc.and.ftest(3)<1+fdevc) then
                            call fract2Cart(ftest,Cart)
                            !Check if the mirror boundary atom is too close to existing atoms
                            iadd=1
                            do jatm=1,ncenter
                                if (jatm==iatm) cycle
                                dist=dsqrt( (Cart(1)-a(jatm)%x)**2 + (Cart(2)-a(jatm)%y)**2 + (Cart(3)-a(jatm)%z)**2 )
                                if (dist<devthres) then !Too close, skip it
                                    iadd=0
                                    exit
                                end if
                            end do
                            if (iadd==1) then
                                nadd=nadd+1
                                if (itime==2) then
                                    a_tmp(ncenter+nadd)=a(iatm)
                                    a_tmp(ncenter+nadd)%x=Cart(1)
                                    a_tmp(ncenter+nadd)%y=Cart(2)
                                    a_tmp(ncenter+nadd)%z=Cart(3)
                                    a_tmp_idx(ncenter+nadd)=iatm
                                end if
                            end if
                        end if
                    end do
                end do
            end do
        end if
    end do
    if (itime==1) then
        ncenter_tmp=ncenter+nadd
        if (allocated(a_tmp)) deallocate(a_tmp)
        if (allocated(a_tmp_idx)) deallocate(a_tmp_idx)
        allocate(a_tmp(ncenter_tmp),a_tmp_idx(ncenter_tmp))
        a_tmp(1:ncenter)=a(1:ncenter)
        forall(i=1:ncenter) a_tmp_idx(i)=i
    end if
end do
end subroutine



!!!------- Check if a point is close enough to any cell plane
!pos: XYZ coordinate
!thres: Threshold of determination in Bohr
!ionplane=1: On plane, =0: Not
subroutine check_on_plane(pos,thres,ionplane)
use defvar
implicit real*8 (a-h,o-z)
real*8 pos(3),fract(3),thres
integer ionplane

call getcellabc(asize,bsize,csize,alpha,beta,gamma)
call Cart2fract(pos,fract)
xdiff=asize*abs(fract(1)-nint(fract(1)))
ydiff=bsize*abs(fract(2)-nint(fract(2)))
zdiff=csize*abs(fract(3)-nint(fract(3)))
ionplane=0
if (xdiff<thres.or.ydiff<thres.or.zdiff<thres) ionplane=1
end subroutine



!!!-------- Back up current PBC information to memory
subroutine savePBCinfo
use defvar
ifPBC_bk=ifPBC
cellv1_bk=cellv1
cellv2_bk=cellv2
cellv3_bk=cellv3
end subroutine



!!!-------- Restore backed up PBC information
subroutine loadPBCinfo
use defvar
ifPBC=ifPBC_bk
cellv1=cellv1_bk
cellv2=cellv2_bk
cellv3=cellv3_bk
call init_PBC
end subroutine



!!!-------- Convert index of a grid outside the cell into intracell index
!Note that grid index starts from 1, so 0 in X direction should be treated as nx
subroutine PBCgrididx(ix,iy,iz)
use defvar
integer ix,iy,iz
ix=ix-floor(float(ix-1)/nx)*nx
iy=iy-floor(float(iy-1)/ny)*ny
iz=iz-floor(float(iz-1)/nz)*nz
end subroutine
!!!-------- Wrap index of a grid in direction 1 into intracell index
subroutine PBCgrididx1(ix)
use defvar
integer ix
ix=ix-floor(float(ix-1)/nx)*nx
end subroutine
!!!-------- Wrap index of a grid in direction 2 into intracell index
subroutine PBCgrididx2(iy)
use defvar
integer iy
iy=iy-floor(float(iy-1)/ny)*ny
end subroutine
!!!-------- Wrap index of a grid in direction 3 into intracell index
subroutine PBCgrididx3(iz)
use defvar
integer iz
iz=iz-floor(float(iz-1)/nz)*nz
end subroutine



!!!-------- Load cell information from [Cell].txt in current folder if available
!The format of this file should be identical to content below [Cell] field of .molden file
subroutine loadcellinfo_txt
use defvar
implicit real*8 (a-h,o-z)
character selectyn,c80tmp*80

ifileid=11
inquire(file="[Cell].txt",exist=alive)
if (alive) then
    write(*,"(a)") " Cell information is not defined in input file, but [Cell].txt is found in current folder, do you want to load cell information from it? (y/n)"
    read(*,*) selectyn
    if (selectyn=='y'.or.selectyn=='Y') then
        open(ifileid,file="[Cell].txt",status="old")
        read(ifileid,"(a)") c80tmp
        read(c80tmp,*,iostat=ierror) alen,blen,clen,anga,angb,angc
        if (ierror==0) then !Load as cell parameters
            call abc2cellv(alen/b2a,blen/b2a,clen/b2a,anga,angb,angc)
            ifPBC=3
        else !Load as cell vectors
            read(c80tmp,*) cellv1
            ifPBC=1
            read(ifileid,*,iostat=ierror) cellv2
            if (ierror/=0) then
                cellv2=0
            else
                ifPBC=ifPBC+1
                read(ifileid,*,iostat=ierror) cellv3
                if (ierror/=0) then
                    cellv3=0
                else
                    ifPBC=ifPBC+1
                end if
            end if
            cellv1=cellv1/b2a
            cellv2=cellv2/b2a
            cellv3=cellv3/b2a
        end if
        close(ifileid)
    end if
end if
end subroutine




!!!-------- Calculate spacing between cell planes
!h,k,l: Miller index
!d: Returned spacing in Angstrom
!Ref: Triclinic form in https://en.wikipedia.org/wiki/Crystal_structure
subroutine cellplane_spacing(h,k,l,d)
use defvar
use util
implicit real*8 (a-h,o-z)
integer h,k,l
real*8 d

call getcellabc(asize,bsize,csize,alpha,beta,gamma)
arad=ang2rad(alpha)
brad=ang2rad(beta)
grad=ang2rad(gamma)
sina=sin(arad)
sinb=sin(brad)
sing=sin(grad)
cosa=cos(arad)
cosb=cos(brad)
cosg=cos(grad)

tmp1=h**2/asize**2*sina**2 + k**2/bsize**2*sinb**2 + l**2/csize**2*sing**2
tmp2=2*k*l/bsize/csize*(cosb*cosg-cosa) + 2*h*l/asize/csize*(cosg*cosa-cosb) + 2*h*k/asize/bsize*(cosa*cosb-cosg)
tmp3=1-cosa**2-cosb**2-cosg**2+2*cosa*cosb*cosg

d=(tmp1+tmp2)/tmp3
d=1D0/dsqrt(d)
end subroutine




!!!------------ Wrap all atoms into the center cell
subroutine PBCwrap_atoms
use defvar
implicit real*8 (a-h,o-z)
real*8 rcoord(3),fcoord(3)
do iatm=1,ncenter
    rcoord(1)=a(iatm)%x
    rcoord(2)=a(iatm)%y
    rcoord(3)=a(iatm)%z
    call Cart2fract(rcoord,fcoord)
    do idir=1,3
        if (fcoord(idir)>1) then
            fcoord(idir)=fcoord(idir)-int(fcoord(idir))
        else if (fcoord(idir)<0) then
            fcoord(idir)=fcoord(idir)+ceiling(abs(fcoord(idir)))
        end if
    end do
    call fract2Cart(fcoord,rcoord)
    a(iatm)%x=rcoord(1)
    a(iatm)%y=rcoord(2)
    a(iatm)%z=rcoord(3)
end do
end subroutine



!!---------- Check if any atom outside cell
!iout=1: There are atom(s) outside  =0: All in cell
subroutine check_atom_outcell(iout)
use defvar
implicit real*8 (a-h,o-z)
real*8 rcoord(3),fcoord(3)
iout=0
do iatm=1,ncenter
    rcoord(1)=a(iatm)%x
    rcoord(2)=a(iatm)%y
    rcoord(3)=a(iatm)%z
    call Cart2fract(rcoord,fcoord)
    if (any(fcoord(:)>1)) iout=1
end do
end subroutine




!!---------- Unified driver for crystal cell transformations (Options 29, 30, 31, 32, 33 in geom_operation)
!imode=1: Automatic orthogonalization (Option 29)
!imode=2: User-specified transformation matrix (Option 30)
!imode=3: Reduce to primitive cell (Option 31)
!imode=4: Cleave surface slab with specified Miller index (Option 32)
!imode=5: Build heterostructure from two periodic structures (Option 33)
!itransformed=1: Geometry and cell were updated, =0: Unchanged or cancelled
subroutine cell_trans_driver(imode, itransformed)
use defvar
use deftype
use util
implicit none
integer, intent(in) :: imode
integer, intent(out) :: itransformed

itransformed = 0
if (imode == 1) then
    call mode_orthocell_auto(itransformed)
else if (imode == 2) then
    call mode_cell_transform_custom(itransformed)
else if (imode == 3) then
    call mode_find_primcell(itransformed)
else if (imode == 4) then
    call mode_cleave_slab(itransformed)
else if (imode == 5) then
    call mode_build_hetero(itransformed)
end if

contains

    !=======================================================================
    ! Shared low-level crystallographic and lattice utility routines
    !=======================================================================

    !!--- Greatest common divisor of 2 integers
    pure integer function ct_gcd2(a_in, b_in)
    integer, intent(in) :: a_in, b_in
    integer :: x, y, t
    x = abs(a_in)
    y = abs(b_in)
    do while (y /= 0)
        t = mod(x, y)
        x = y
        y = t
    end do
    ct_gcd2 = x
    end function

    !!--- Greatest common divisor of 3 integers
    pure integer function ct_gcd3(a_in, b_in, c_in)
    integer, intent(in) :: a_in, b_in, c_in
    ct_gcd3 = ct_gcd2(ct_gcd2(a_in, b_in), c_in)
    end function

    !!--- Exact integer determinant of a 3x3 integer matrix
    pure integer function ct_det3_int(M)
    integer, intent(in) :: M(3,3)
    ct_det3_int = M(1,1)*(M(2,2)*M(3,3) - M(2,3)*M(3,2)) &
                - M(1,2)*(M(2,1)*M(3,3) - M(2,3)*M(3,1)) &
                + M(1,3)*(M(2,1)*M(3,2) - M(2,2)*M(3,1))
    end function

    !!--- Exact real determinant of a 3x3 real matrix (preserves sign)
    pure double precision function ct_det3_real(M)
    double precision, intent(in) :: M(3,3)
    ct_det3_real = M(1,1)*(M(2,2)*M(3,3) - M(2,3)*M(3,2)) &
                 - M(1,2)*(M(2,1)*M(3,3) - M(2,3)*M(3,1)) &
                 + M(1,3)*(M(2,1)*M(3,2) - M(2,2)*M(3,1))
    end function

    !!--- Compute 3D cell angles (alpha, beta, gamma) and max deviation from 90 deg
    subroutine ct_cell_angles_3d(Hmat, alpha, beta, gamma, maxdev)
    double precision, intent(in) :: Hmat(3,3)
    double precision, intent(out) :: alpha, beta, gamma, maxdev
    alpha = vecang_arr(Hmat(:,2), Hmat(:,3))
    beta  = vecang_arr(Hmat(:,1), Hmat(:,3))
    gamma = vecang_arr(Hmat(:,1), Hmat(:,2))
    maxdev = max(abs(alpha - 90D0), abs(beta - 90D0), abs(gamma - 90D0))
    end subroutine

    !!--- Validate 2D/3D periodicity, initialize PBC, load H_old, and print current cell parameters
    subroutine ct_init_and_check(H_old, iok)
    double precision, intent(out) :: H_old(3,3)
    integer, intent(out) :: iok
    double precision :: ang1, ang2, ang3, tmpdev, e3(3)

    iok = 0
    if (ifPBC/=2 .and. ifPBC/=3) then
        write(*,"(a)") " Error: This function only supports 2D and 3D periodic systems!"
        write(*,*) "Press ENTER button to continue"
        read(*,*)
        return
    end if

    call init_PBC
    H_old(:,1) = cellv1(:)
    H_old(:,2) = cellv2(:)
    H_old(:,3) = cellv3(:)

    if (ifPBC == 3) then
        if (abs(ct_det3_real(H_old)) < 1D-10) then
            write(*,"(a)") " Error: Current 3D cell vectors are linearly dependent (zero cell volume)!"
            write(*,*) "Press ENTER button to continue"
            read(*,*)
            return
        end if
        call ct_cell_angles_3d(H_old, ang1, ang2, ang3, tmpdev)
        write(*,"(/,a)") " Current 3D cell parameters:"
        write(*,"('   a=',f10.5,'  b=',f10.5,'  c=',f10.5,' Angstrom')") &
            dsqrt(sum(cellv1**2))*b2a, dsqrt(sum(cellv2**2))*b2a, dsqrt(sum(cellv3**2))*b2a
        write(*,"('   Alpha=',f9.4,'  Beta=',f9.4,'  Gamma=',f9.4,' degree')") ang1, ang2, ang3
    else
        call vecprodv(cellv1, cellv2, e3)
        if (dsqrt(sum(e3**2)) < 1D-10) then
            write(*,"(a)") " Error: Current 2D cell vectors are collinear (zero cell area)!"
            write(*,*) "Press ENTER button to continue"
            read(*,*)
            return
        end if
        ang3 = vecang_arr(cellv1, cellv2)
        write(*,"(/,a)") " Current 2D cell parameters:"
        write(*,"('   a=',f10.5,'  b=',f10.5,' Angstrom   Gamma=',f9.4,' degree')") &
            dsqrt(sum(cellv1**2))*b2a, dsqrt(sum(cellv2**2))*b2a, ang3
    end if
    iok = 1
    end subroutine

    !!--- 2D Gauss lattice reduction on two 3D vectors (u1, u2), returning unimodular Umat2 (det=+1)
    subroutine ct_gauss_2d(v1_in, v2_in, u1, u2, Umat2)
    double precision, intent(in) :: v1_in(3), v2_in(3)
    double precision, intent(out) :: u1(3), u2(3)
    integer, intent(out) :: Umat2(2,2)
    double precision :: vtmp(3), u2_new(3), n1, n2, n2new
    integer :: iter, mu, itmp(2)
    u1 = v1_in
    u2 = v2_in
    Umat2 = reshape((/ 1, 0, 0, 1 /), (/ 2, 2 /))
    do iter = 1, 1000
        n1 = dot_product(u1, u1)
        n2 = dot_product(u2, u2)
        if (n2 < n1 - 1D-12*max(n1, 1D0)) then
            vtmp = u1; u1 = u2; u2 = vtmp
            itmp = Umat2(:,1); Umat2(:,1) = Umat2(:,2); Umat2(:,2) = itmp
            n1 = dot_product(u1, u1)
            n2 = dot_product(u2, u2)
        end if
        if (n1 < 1D-16) exit
        mu = nint(dot_product(u1, u2) / n1)
        if (mu == 0) exit
        u2_new = u2 - dble(mu) * u1
        n2new = dot_product(u2_new, u2_new)
        if (n2new >= n2 - 1D-12*n1) exit
        u2 = u2_new
        Umat2(:,2) = Umat2(:,2) - mu * Umat2(:,1)
    end do
    if (Umat2(1,1)*Umat2(2,2) - Umat2(1,2)*Umat2(2,1) < 0) then
        u2 = -u2
        Umat2(:,2) = -Umat2(:,2)
    end if
    end subroutine

    !!--- Gram-Schmidt orthogonalization for 3x3 column basis
    subroutine ct_gs_3x3(B, Bstar, mu, Bnorm2)
    double precision, intent(in) :: B(3,3)
    double precision, intent(out) :: Bstar(3,3), mu(3,3), Bnorm2(3)
    integer :: i, j
    mu = 0D0
    do i = 1, 3
        Bstar(:,i) = B(:,i)
        do j = 1, i - 1
            if (Bnorm2(j) > 1D-16) then
                mu(i,j) = dot_product(B(:,i), Bstar(:,j)) / Bnorm2(j)
            else
                mu(i,j) = 0D0
            end if
            Bstar(:,i) = Bstar(:,i) - mu(i,j) * Bstar(:,j)
        end do
        Bnorm2(i) = dot_product(Bstar(:,i), Bstar(:,i))
    end do
    end subroutine

    !!--- 3D LLL lattice reduction (delta=0.99), returning reduced basis B and unimodular U (det=+1)
    subroutine ct_lll_3d(H_in, B, U)
    double precision, intent(in) :: H_in(3,3)
    double precision, intent(out) :: B(3,3)
    integer, intent(out) :: U(3,3)
    double precision :: Bstar(3,3), mu(3,3), Bnorm2(3), vtmp(3)
    integer :: k, j, q, iter, itmp(3)
    B = H_in
    U = 0
    U(1,1) = 1; U(2,2) = 1; U(3,3) = 1
    k = 2
    do iter = 1, 2000
        if (k > 3) exit
        call ct_gs_3x3(B, Bstar, mu, Bnorm2)
        do j = k - 1, 1, -1
            if (abs(mu(k,j)) > 0.5D0 + 1D-9) then
                q = nint(mu(k,j))
                B(:,k) = B(:,k) - dble(q) * B(:,j)
                U(:,k) = U(:,k) - q * U(:,j)
                call ct_gs_3x3(B, Bstar, mu, Bnorm2)
            end if
        end do
        if (Bnorm2(k) >= (0.99D0 - mu(k,k-1)**2)*Bnorm2(k-1) - 1D-12*Bnorm2(k-1)) then
            k = k + 1
        else
            vtmp = B(:,k-1); B(:,k-1) = B(:,k); B(:,k) = vtmp
            itmp = U(:,k-1); U(:,k-1) = U(:,k); U(:,k) = itmp
            k = max(k - 1, 2)
        end if
    end do
    if (ct_det3_int(U) < 0) then
        B(:,3) = -B(:,3)
        U(:,3) = -U(:,3)
    end if
    end subroutine

    !!--- Upper-triangular Hermite Normal Form of full-rank 3 x ncols integer matrix via column operations
    subroutine ct_hnf_3xn(ncols, A_in, Hnf)
    integer, intent(in) :: ncols, A_in(3, ncols)
    integer, intent(out) :: Hnf(3, 3)
    integer(kind=8), allocatable :: W(:,:)
    integer(kind=8) :: minval_nz, q, itmp(3)
    integer :: j, pcol, iter

    allocate(W(3, ncols))
    W = int(A_in, kind=8)

    !Step 1: Reduce row 3 across all columns, placing positive GCD pivot in column 3
    do iter = 1, 4000
        minval_nz = huge(1_8)
        pcol = 0
        do j = 1, ncols
            if (W(3,j) /= 0_8 .and. abs(W(3,j)) < minval_nz) then
                minval_nz = abs(W(3,j))
                pcol = j
            end if
        end do
        if (pcol == 0) exit
        if (pcol /= 3) then
            itmp = W(:,3); W(:,3) = W(:,pcol); W(:,pcol) = itmp
        end if
        if (W(3,3) < 0_8) W(:,3) = -W(:,3)
        if (all(W(3,1:2) == 0_8) .and. (ncols <= 3 .or. all(W(3,4:ncols) == 0_8))) exit
        do j = 1, ncols
            if (j == 3) cycle
            if (W(3,j) /= 0_8) then
                q = W(3,j) / W(3,3)
                if (q == 0_8) q = sign(1_8, W(3,j))
                W(:,j) = W(:,j) - q * W(:,3)
            end if
        end do
    end do

    !Step 2: Reduce row 2 across columns {1, 2, 4..ncols} (preserving zero row 3), pivot in column 2
    do iter = 1, 4000
        minval_nz = huge(1_8)
        pcol = 0
        do j = 1, ncols
            if (j == 3) cycle
            if (W(2,j) /= 0_8 .and. abs(W(2,j)) < minval_nz) then
                minval_nz = abs(W(2,j))
                pcol = j
            end if
        end do
        if (pcol == 0) exit
        if (pcol /= 2) then
            itmp = W(:,2); W(:,2) = W(:,pcol); W(:,pcol) = itmp
        end if
        if (W(2,2) < 0_8) W(:,2) = -W(:,2)
        if (W(2,1) == 0_8 .and. (ncols <= 3 .or. all(W(2,4:ncols) == 0_8))) exit
        do j = 1, ncols
            if (j == 2 .or. j == 3) cycle
            if (W(2,j) /= 0_8) then
                q = W(2,j) / W(2,2)
                if (q == 0_8) q = sign(1_8, W(2,j))
                W(:,j) = W(:,j) - q * W(:,2)
            end if
        end do
    end do

    !Step 3: Reduce row 1 across columns {1, 4..ncols} (preserving zero rows 2-3), pivot in column 1
    do iter = 1, 4000
        minval_nz = huge(1_8)
        pcol = 0
        do j = 1, ncols
            if (j == 2 .or. j == 3) cycle
            if (W(1,j) /= 0_8 .and. abs(W(1,j)) < minval_nz) then
                minval_nz = abs(W(1,j))
                pcol = j
            end if
        end do
        if (pcol == 0) exit
        if (pcol /= 1) then
            itmp = W(:,1); W(:,1) = W(:,pcol); W(:,pcol) = itmp
        end if
        if (W(1,1) < 0_8) W(:,1) = -W(:,1)
        if (ncols <= 3 .or. all(W(1,4:ncols) == 0_8)) exit
        do j = 4, ncols
            if (W(1,j) /= 0_8) then
                q = W(1,j) / W(1,1)
                if (q == 0_8) q = sign(1_8, W(1,j))
                W(:,j) = W(:,j) - q * W(:,1)
            end if
        end do
    end do

    !Step 4: Canonicalize upper off-diagonals modulo diagonal pivots
    if (W(2,2) > 0_8) then
        q = floor(dble(W(2,3)) / dble(W(2,2)))
        W(:,3) = W(:,3) - q * W(:,2)
    end if
    if (W(1,1) > 0_8) then
        q = floor(dble(W(1,2)) / dble(W(1,1)))
        W(:,2) = W(:,2) - q * W(:,1)
        q = floor(dble(W(1,3)) / dble(W(1,1)))
        W(:,3) = W(:,3) - q * W(:,1)
    end if

    Hnf = int(W(:,1:3))
    deallocate(W)
    end subroutine

    !!--- Proper rigid rotation matrix R (det=+1) aligning H(:,1)->+X and H(:,1)xH(:,2)->+Z
    subroutine ct_align_rotmat(H_in, Rmat, H_aligned)
    double precision, intent(in) :: H_in(3,3)
    double precision, intent(out) :: Rmat(3,3), H_aligned(3,3)
    double precision :: e1(3), e2(3), e3(3)
    integer :: i, j
    e1 = H_in(:,1) / dsqrt(sum(H_in(:,1)**2))
    call vecprodv(H_in(:,1), H_in(:,2), e3)
    e3 = e3 / dsqrt(sum(e3**2))
    call vecprodv(e3, e1, e2)
    Rmat(1,:) = e1(:)
    Rmat(2,:) = e2(:)
    Rmat(3,:) = e3(:)
    H_aligned = matmul(Rmat, H_in)
    do i = 1, 3
        do j = 1, 3
            if (abs(H_aligned(i,j)) < 1D-10) H_aligned(i,j) = 0D0
        end do
    end do
    end subroutine

    !!--- Populate atoms for an exact integer matrix Pmat_i using HNF coset enumeration
    subroutine ct_populate_int_cell(H_orig, Pmat_i, H_new, H_aligned, Nmult)
    double precision, intent(in) :: H_orig(3,3), H_new(3,3), H_aligned(3,3)
    integer, intent(in) :: Pmat_i(3,3)
    integer, intent(out) :: Nmult
    double precision :: H_new_inv(3,3), tvec(3), rcoord(3), fcoord(3), rnew(3)
    integer :: Hnf(3,3), ncenter_old, icen, iatm, t1, t2, t3, idir
    type(atomtype), allocatable :: a_old(:)

    call ct_hnf_3xn(3, Pmat_i, Hnf)
    Nmult = Hnf(1,1) * Hnf(2,2) * Hnf(3,3)
    H_new_inv = invmat_3x3(H_new)
    ncenter_old = ncenter
    allocate(a_old(ncenter_old))
    a_old = a
    deallocate(a)
    ncenter = ncenter_old * Nmult
    allocate(a(ncenter))

    icen = 0
    do t1 = 0, Hnf(1,1) - 1
        do t2 = 0, Hnf(2,2) - 1
            do t3 = 0, Hnf(3,3) - 1
                tvec = dble(t1)*H_orig(:,1) + dble(t2)*H_orig(:,2) + dble(t3)*H_orig(:,3)
                do iatm = 1, ncenter_old
                    rcoord(1) = a_old(iatm)%x + tvec(1)
                    rcoord(2) = a_old(iatm)%y + tvec(2)
                    rcoord(3) = a_old(iatm)%z + tvec(3)
                    fcoord = matmul(H_new_inv, rcoord)
                    do idir = 1, ifPBC
                        fcoord(idir) = fcoord(idir) - floor(fcoord(idir))
                        if (abs(fcoord(idir)) < 1D-10 .or. abs(fcoord(idir) - 1D0) < 1D-10) fcoord(idir) = 0D0
                    end do
                    rnew = matmul(H_aligned, fcoord)
                    icen = icen + 1
                    a(icen) = a_old(iatm)
                    a(icen)%x = rnew(1)
                    a(icen)%y = rnew(2)
                    a(icen)%z = rnew(3)
                end do
            end do
        end do
    end do
    deallocate(a_old)
    end subroutine

    !!--- Update global Multiwfn PBC cell vectors, electron count, connectivity, and fragment list
    subroutine ct_update_pbc_globals(H_aligned, nelec_fac)
    double precision, intent(in) :: H_aligned(3,3), nelec_fac
    integer :: i
    cellv1(:) = H_aligned(:,1)
    cellv2(:) = H_aligned(:,2)
    if (ifPBC == 3) then
        cellv3(:) = H_aligned(:,3)
    else
        cellv3(:) = 0D0
    end if
    call init_PBC
    nelec = nelec * nelec_fac
    if (allocated(connmat)) deallocate(connmat)
    if (allocated(fragatm)) deallocate(fragatm)
    allocate(fragatm(ncenter))
    nfragatm = ncenter
    forall (i = 1:nfragatm) fragatm(i) = i
    end subroutine

    !!--- Print transformation matrix M (new vectors = M * old vectors) and updated cell parameters
    subroutine ct_print_trans_summary(Mrow, is_int_mat, ncenter_old, det_val, label_hdr)
    double precision, intent(in) :: Mrow(3,3), det_val
    logical, intent(in) :: is_int_mat
    integer, intent(in) :: ncenter_old
    character(len=*), intent(in) :: label_hdr
    double precision :: a_len, b_len, c_len, alpha, beta, gamma

    write(*,*)
    write(*,*) "Transformation completed!"
    if (len_trim(label_hdr) > 0) then
        write(*,"(a,'   (Number of atoms:',i7,' ->',i7,')')") trim(label_hdr), ncenter_old, ncenter
    else
        write(*,"(' Determinant det(M):',f10.5,'   (Number of atoms:',i7,' ->',i7,')')") det_val, ncenter_old, ncenter
    end if

    write(*,*) "Transformation matrix M (new cell vectors = M * old cell vectors):"
    if (is_int_mat) then
        if (ifPBC == 3) then
            write(*,"('   a'' =',i4,'*a',sp,i4,'*b',i4,'*c',ss)") nint(Mrow(1,1)), nint(Mrow(1,2)), nint(Mrow(1,3))
            write(*,"('   b'' =',i4,'*a',sp,i4,'*b',i4,'*c',ss)") nint(Mrow(2,1)), nint(Mrow(2,2)), nint(Mrow(2,3))
            write(*,"('   c'' =',i4,'*a',sp,i4,'*b',i4,'*c',ss)") nint(Mrow(3,1)), nint(Mrow(3,2)), nint(Mrow(3,3))
            write(*,"(3x,3i6)") nint(Mrow(1,1)), nint(Mrow(1,2)), nint(Mrow(1,3))
            write(*,"(3x,3i6)") nint(Mrow(2,1)), nint(Mrow(2,2)), nint(Mrow(2,3))
            write(*,"(3x,3i6)") nint(Mrow(3,1)), nint(Mrow(3,2)), nint(Mrow(3,3))
        else
            write(*,"('   a'' =',i4,'*a',sp,i4,'*b',ss)") nint(Mrow(1,1)), nint(Mrow(1,2))
            write(*,"('   b'' =',i4,'*a',sp,i4,'*b',ss)") nint(Mrow(2,1)), nint(Mrow(2,2))
            write(*,"(3x,2i6)") nint(Mrow(1,1)), nint(Mrow(1,2))
            write(*,"(3x,2i6)") nint(Mrow(2,1)), nint(Mrow(2,2))
        end if
    else
        if (ifPBC == 3) then
            write(*,"('   a'' =',f9.5,'*a',sp,f9.5,'*b',f9.5,'*c',ss)") Mrow(1,1), Mrow(1,2), Mrow(1,3)
            write(*,"('   b'' =',f9.5,'*a',sp,f9.5,'*b',f9.5,'*c',ss)") Mrow(2,1), Mrow(2,2), Mrow(2,3)
            write(*,"('   c'' =',f9.5,'*a',sp,f9.5,'*b',f9.5,'*c',ss)") Mrow(3,1), Mrow(3,2), Mrow(3,3)
            write(*,"(3x,3f11.5)") Mrow(1,1), Mrow(1,2), Mrow(1,3)
            write(*,"(3x,3f11.5)") Mrow(2,1), Mrow(2,2), Mrow(2,3)
            write(*,"(3x,3f11.5)") Mrow(3,1), Mrow(3,2), Mrow(3,3)
        else
            write(*,"('   a'' =',f9.5,'*a',sp,f9.5,'*b',ss)") Mrow(1,1), Mrow(1,2)
            write(*,"('   b'' =',f9.5,'*a',sp,f9.5,'*b',ss)") Mrow(2,1), Mrow(2,2)
            write(*,"(3x,2f11.5)") Mrow(1,1), Mrow(1,2)
            write(*,"(3x,2f11.5)") Mrow(2,1), Mrow(2,2)
        end if
    end if

    write(*,*) "New cell vectors (in Angstrom):"
    write(*,"('   Cell vector 1:',3f11.5,'   Norm:',f11.5)") cellv1*b2a, dsqrt(sum(cellv1**2))*b2a
    write(*,"('   Cell vector 2:',3f11.5,'   Norm:',f11.5)") cellv2*b2a, dsqrt(sum(cellv2**2))*b2a
    if (ifPBC == 3) then
        write(*,"('   Cell vector 3:',3f11.5,'   Norm:',f11.5)") cellv3*b2a, dsqrt(sum(cellv3**2))*b2a
        call getcellabc(a_len, b_len, c_len, alpha, beta, gamma)
        write(*,"(' New cell angles:  Alpha=',f9.4,'  Beta=',f9.4,'  Gamma=',f9.4,' degree')") alpha, beta, gamma
    else
        gamma = vecang_arr(cellv1, cellv2)
        write(*,"(' New cell angle:   Gamma=',f9.4,' degree')") gamma
    end if
    end subroutine

    !=======================================================================
    ! Mode 1 (Option 29): Automatic cell orthogonalization
    !=======================================================================

    subroutine mode_orthocell_auto(itrans)
    integer, intent(out) :: itrans
    integer, parameter :: max_cand_cap = 200
    double precision, parameter :: exact_ang_tol = 1D-2
    double precision, parameter :: already_ortho_tol = 1D-3
    integer, parameter :: auto_Nmax_exact = 12
    integer :: Nmax, npar, ipar, isel, i, icand, iforce_ortho, idim, iok, ncenter_old, ios, auto_limit
    integer :: P_chosen(3,3), P_ident(3,3), N_chosen
    integer, allocatable :: bestP_N(:,:,:), par_N(:), par_P(:,:,:)
    logical, allocatable :: found_N(:)
    double precision, allocatable :: bestAng_N(:), bestLsum_N(:), bestAlign_N(:), par_ang(:), par_lsum(:)
    double precision :: H_old(3,3), H_test(3,3), ang1, ang2, ang3, orig_angerr
    double precision :: L1, L2, L3, max_angerr, best_so_far, strain_pct
    double precision :: user_ang_tol, eff_tol, already_tol, filter_tol
    logical :: is_aligned, matched_auto
    character(len=200) :: line_in
    character(len=80) :: lbl

    itrans = 0
    call ct_init_and_check(H_old, iok)
    if (iok == 0) return

    if (ifPBC == 3) then
        call ct_cell_angles_3d(H_old, ang1, ang2, ang3, orig_angerr)
    else
        ang3 = vecang_arr(cellv1, cellv2)
        orig_angerr = abs(ang3 - 90D0)
    end if

    !Ask user for maximum allowed deviation from 90 deg (ENTER -> 0 deg, exact orthogonal cell)
    do while (.true.)
        write(*,"(/,a)") " Input maximum allowed deviation of cell angles from 90 degree, e.g. 2.5"
        write(*,"(a)")   " If press ENTER button directly, 0 degree (exact orthogonality) will be required (""q"" to cancel):"
        read(*,"(a)") line_in
        line_in = adjustl(line_in)
        if (len_trim(line_in) == 0) then
            user_ang_tol = 0D0
            exit
        else if (trim(line_in) == 'q' .or. trim(line_in) == 'Q') then
            write(*,*) "Cancelled."
            return
        else
            read(line_in, *, iostat=ios) user_ang_tol
            if (ios == 0 .and. user_ang_tol >= 0D0 .and. user_ang_tol < 45D0) exit
            write(*,*) "Error: Please input a non-negative angle deviation less than 45 degree!"
        end if
    end do

    if (user_ang_tol <= exact_ang_tol) then
        eff_tol = exact_ang_tol
        already_tol = already_ortho_tol
    else
        eff_tol = user_ang_tol
        already_tol = user_ang_tol
    end if

    !Check if current cell already satisfies the orthogonality requirement
    if (orig_angerr <= already_tol) then
        if (ifPBC == 3) then
            is_aligned = (abs(cellv1(2)) < 1D-6 .and. abs(cellv1(3)) < 1D-6 .and. cellv1(1) > 0D0 .and. &
                          abs(cellv2(3)) < 1D-6 .and. cellv2(2) > 0D0 .and. cellv3(3) > 0D0)
        else
            is_aligned = (abs(cellv1(2)) < 1D-6 .and. abs(cellv1(3)) < 1D-6 .and. cellv1(1) > 0D0 .and. &
                          abs(cellv2(3)) < 1D-6 .and. cellv2(2) > 0D0)
        end if
        if (is_aligned) then
            if (user_ang_tol <= exact_ang_tol) then
                write(*,"(a)") " The current cell is already orthogonal and aligned with Cartesian axes."
            else
                write(*,"(a,f7.4,a,f7.4,a)") " The current cell already satisfies the allowed deviation (max dev:", &
                    orig_angerr, " <= ", user_ang_tol, " deg) and is aligned with Cartesian axes."
            end if
            return
        else
            if (user_ang_tol <= exact_ang_tol) then
                write(*,"(a)") " The current cell is already orthogonal in angles, aligning cell vectors with Cartesian axes..."
            else
                write(*,"(a,f7.4,a)") " The current cell already satisfies the allowed deviation (max dev:", &
                    orig_angerr, " deg), aligning cell vectors with Cartesian axes..."
            end if
            P_ident = 0
            P_ident(1,1) = 1; P_ident(2,2) = 1; P_ident(3,3) = 1
            if (ifPBC == 3 .and. ct_det3_real(H_old) < 0D0) P_ident(3,3) = -1
            ncenter_old = ncenter
            call ortho_apply_and_update(H_old, P_ident, 0, strain_pct)
            if (ifPBC == 3) then
                write(lbl,"(' Cell volume multiplier:',i4)") 1
            else
                write(lbl,"(' Cell area multiplier:  ',i4)") 1
            end if
            call ct_print_trans_summary(dble(transpose(P_ident)), .true., ncenter_old, 1D0, lbl)
            itrans = 1
            return
        end if
    end if

    Nmax = 24
    do while (.true.)
        if (allocated(found_N)) deallocate(found_N, bestP_N, bestAng_N, bestLsum_N, bestAlign_N)
        allocate(found_N(Nmax), bestP_N(3,3,Nmax), bestAng_N(Nmax), bestLsum_N(Nmax), bestAlign_N(Nmax))
        found_N = .false.; bestP_N = 0; bestAng_N = 999D0; bestLsum_N = 1D99; bestAlign_N = -1D99

        if (user_ang_tol <= exact_ang_tol) then
            auto_limit = min(Nmax, auto_Nmax_exact)
            write(*,"(/,a,i4,a)") " Searching for orthogonal supercell (max cell size multiplier:", Nmax, ")..."
        else
            auto_limit = Nmax
            write(*,"(/,a,i4,a,f6.2,a)") " Searching for orthogonal/nearly-orthogonal supercell (max multiplier:", &
                Nmax, ", max angle dev:", user_ang_tol, " deg)..."
        end if

        if (ifPBC == 2) then
            call ortho_search_2d(H_old, Nmax, found_N, bestP_N, bestAng_N, bestLsum_N, bestAlign_N)
        else
            call ortho_search_3d(H_old, Nmax, found_N, bestP_N, bestAng_N, bestLsum_N, bestAlign_N, &
                auto_limit, eff_tol)
        end if

        matched_auto = .false.
        do i = 1, auto_limit
            if (found_N(i) .and. bestAng_N(i) <= eff_tol) then
                N_chosen = i
                P_chosen = bestP_N(:,:,i)
                max_angerr = bestAng_N(i)
                matched_auto = .true.
                exit
            end if
        end do

        if (matched_auto) then
            call ortho_orient_P(H_old, P_chosen, ifPBC)
            ncenter_old = ncenter
            call ortho_apply_and_update(H_old, P_chosen, 0, strain_pct)
            if (ifPBC == 3) then
                write(lbl,"(' Cell volume multiplier:',i4)") N_chosen
            else
                write(lbl,"(' Cell area multiplier:  ',i4)") N_chosen
            end if
            call ct_print_trans_summary(dble(transpose(P_chosen)), .true., ncenter_old, dble(N_chosen), lbl)
            if (max_angerr > exact_ang_tol) then
                write(*,"(' Max deviation from 90 degree:',f8.4,' deg (unstrained crystal geometry preserved)')") max_angerr
            end if
            itrans = 1
            deallocate(found_N, bestP_N, bestAng_N, bestLsum_N, bestAlign_N)
            return
        end if

        if (allocated(par_N)) deallocate(par_N, par_P, par_ang, par_lsum)
        allocate(par_N(Nmax), par_P(3,3,Nmax), par_ang(Nmax), par_lsum(Nmax))
        npar = 0
        best_so_far = orig_angerr - 1D-3
        do i = 1, Nmax
            if (.not. found_N(i)) cycle
            if (bestAng_N(i) < best_so_far - 1D-3) then
                npar = npar + 1
                par_N(npar) = i
                par_P(:,:,npar) = bestP_N(:,:,i)
                par_ang(npar) = bestAng_N(i)
                par_lsum(npar) = bestLsum_N(i)
                best_so_far = bestAng_N(i)
                if (bestAng_N(i) <= 1D-3) exit
            end if
        end do

        filter_tol = max(5D0, eff_tol)
        if (npar > 0) then
            if (par_ang(npar) <= filter_tol) then
                ipar = 0
                do i = 1, npar
                    if (par_ang(i) <= filter_tol) then
                        ipar = ipar + 1
                        par_N(ipar) = par_N(i)
                        par_P(:,:,ipar) = par_P(:,:,i)
                        par_ang(ipar) = par_ang(i)
                        par_lsum(ipar) = par_lsum(i)
                    end if
                end do
                npar = ipar
            end if
        end if

        write(*,*)
        if (npar == 0) then
            write(*,"(a,i4,a)") " No orthogonal or improved quasi-orthogonal cell was found within multiplier <=", Nmax, "."
        else
            if (user_ang_tol <= exact_ang_tol) then
                write(*,"(a,i4,a)") " No exact orthogonal cell (<= 0.01 deg) was found with multiplier <=", &
                    auto_limit, "."
            else
                write(*,"(a,f6.2,a,i4,a)") " No cell within allowed deviation (<=", user_ang_tol, &
                    " deg) was found with multiplier <=", Nmax, "."
            end if
            write(*,"(a)") " Best orthogonal / quasi-orthogonal supercell candidates found:"
            if (ifPBC == 3) then
                write(*,"(1x,a4,a5,a7,3a9,3a8,a10)") "Idx", "Mult", "Atoms", &
                    "a(A)", "b(A)", "c(A)", "Alpha", "Beta", "Gamma", "Dev(deg)"
            else
                write(*,"(1x,a4,a5,a7,2a10,a9,a11)") "Idx", "Mult", "Atoms", &
                    "a(A)", "b(A)", "Gamma", "Dev(deg)"
            end if
            do i = 1, npar
                call ortho_orient_P(H_old, par_P(:,:,i), ifPBC)
                H_test = matmul(H_old, dble(par_P(:,:,i)))
                L1 = dsqrt(sum(H_test(:,1)**2))*b2a
                L2 = dsqrt(sum(H_test(:,2)**2))*b2a
                if (ifPBC == 3) then
                    L3 = dsqrt(sum(H_test(:,3)**2))*b2a
                    call ct_cell_angles_3d(H_test, ang1, ang2, ang3, max_angerr)
                    write(*,"(1x,i4,i5,i7,3f9.3,3f8.3,f10.4)") i, par_N(i), ncenter*par_N(i), L1, L2, L3, &
                        ang1, ang2, ang3, max_angerr
                else
                    ang3 = vecang_arr(H_test(:,1), H_test(:,2))
                    max_angerr = abs(ang3 - 90D0)
                    write(*,"(1x,i4,i5,i7,2f10.4,f9.3,f11.4)") i, par_N(i), ncenter*par_N(i), L1, L2, ang3, max_angerr
                end if
            end do
        end if

        write(*,*)
        write(*,*) "0 Cancel and return"
        if (npar > 0) write(*,"(a,i3,a)") " 1 ~", npar, ": Select the corresponding candidate above"
        write(*,"(a,i4,a)") " -1 Increase maximum cell size multiplier (current:", Nmax, ") and search again"
        read(*,*) isel

        if (isel == 0) then
            deallocate(found_N, bestP_N, bestAng_N, bestLsum_N, bestAlign_N, par_N, par_P, par_ang, par_lsum)
            return
        else if (isel == -1) then
            write(*,"(a,i4,a)") " Input new maximum cell size multiplier (e.g. 48, upper limit:", max_cand_cap, "):"
            read(*,*) Nmax
            if (Nmax < 2) Nmax = 2
            if (Nmax > max_cand_cap) then
                write(*,"(a,i4)") " Note: Capping maximum cell size multiplier to", max_cand_cap
                Nmax = max_cand_cap
            end if
            cycle
        else if (isel >= 1 .and. isel <= npar) then
            icand = isel
            N_chosen = par_N(icand)
            P_chosen = par_P(:,:,icand)
            H_test = matmul(H_old, dble(P_chosen))
            if (ifPBC == 3) then
                call ct_cell_angles_3d(H_test, ang1, ang2, ang3, max_angerr)
            else
                ang1 = 90D0; ang2 = 90D0
                ang3 = vecang_arr(H_test(:,1), H_test(:,2))
                max_angerr = abs(ang3 - 90D0)
            end if

            iforce_ortho = 0
            if (max_angerr > exact_ang_tol) then
                write(*,*)
                write(*,"(a,f8.4,a)") " This supercell is quasi-orthogonal (max deviation from 90 deg:", max_angerr, " deg)."
                write(*,*) "1 Keep exact unstrained crystal geometry (preserves exact atomic distances)"
                write(*,*) "2 Force exact 90 degree cell angles via slight volume-conserving shear"
                read(*,*) idim
                if (idim == 2) iforce_ortho = 1
            end if

            ncenter_old = ncenter
            call ortho_apply_and_update(H_old, P_chosen, iforce_ortho, strain_pct)
            if (ifPBC == 3) then
                write(lbl,"(' Cell volume multiplier:',i4)") N_chosen
            else
                write(lbl,"(' Cell area multiplier:  ',i4)") N_chosen
            end if
            call ct_print_trans_summary(dble(transpose(P_chosen)), .true., ncenter_old, dble(N_chosen), lbl)
            if (iforce_ortho == 1) then
                if (ifPBC == 3) then
                    write(*,"(' Note: Slight shear deformation applied to enforce exact 90 deg angles')")
                    write(*,"('       Max linear strain:',f8.4,'%  (unstrained supercell angles:',3f9.4,' deg)')") &
                        strain_pct, ang1, ang2, ang3
                else
                    write(*,"(' Note: Slight shear deformation applied to enforce exact 90 deg angle')")
                    write(*,"('       Max linear strain:',f8.4,'%  (unstrained supercell angle:',f9.4,' deg)')") &
                        strain_pct, ang3
                end if
            end if
            itrans = 1
            deallocate(found_N, bestP_N, bestAng_N, bestLsum_N, bestAlign_N, par_N, par_P, par_ang, par_lsum)
            return
        else
            write(*,*) "Invalid selection, please input again."
        end if
    end do
    end subroutine

    subroutine ortho_orient_P(H_orig, Pmat, ndim, best_score)
    double precision, intent(in) :: H_orig(3,3)
    integer, intent(inout) :: Pmat(3,3)
    integer, intent(in) :: ndim
    double precision, intent(out), optional :: best_score
    integer, parameter :: perms3(3,6) = reshape((/ 1,2,3, 1,3,2, 2,1,3, 2,3,1, 3,1,2, 3,2,1 /), (/ 3, 6 /))
    integer :: P_best(3,3), P_try(3,3), ip, s1, s2, s3, perm(3), isign_det_orig, k
    double precision :: H_try(3,3), u_orig(3,3), u_try(3,3), sc, best_sc, nrm
    double precision :: norm_orig(3), norm_try(3)

    do k = 1, 3
        nrm = dsqrt(sum(H_orig(:,k)**2))
        if (nrm > 1D-14) then
            u_orig(:,k) = H_orig(:,k) / nrm
        else
            u_orig(:,k) = 0D0
        end if
    end do

    best_sc = -1D99
    P_best = Pmat

    if (ndim == 2) then
        call vecprodv(H_orig(:,1), H_orig(:,2), norm_orig)
        do ip = 1, 2
            if (ip == 1) then
                perm = (/ 1, 2, 3 /)
            else
                perm = (/ 2, 1, 3 /)
            end if
            do s1 = -1, 1, 2
                do s2 = -1, 1, 2
                    P_try(:,1) = s1 * Pmat(:,perm(1))
                    P_try(:,2) = s2 * Pmat(:,perm(2))
                    P_try(:,3) = (/ 0, 0, 1 /)
                    H_try = matmul(H_orig, dble(P_try))
                    call vecprodv(H_try(:,1), H_try(:,2), norm_try)
                    if (dot_product(norm_try, norm_orig) <= 0D0) cycle
                    u_try(:,1) = H_try(:,1) / dsqrt(sum(H_try(:,1)**2))
                    u_try(:,2) = H_try(:,2) / dsqrt(sum(H_try(:,2)**2))
                    sc = 1.0001D0 * dot_product(u_try(:,1), u_orig(:,1)) &
                       + 1.0000D0 * dot_product(u_try(:,2), u_orig(:,2)) &
                       - 1D-6 * dble(sum(P_try**2))
                    if (sc > best_sc) then
                        best_sc = sc
                        P_best = P_try
                    end if
                end do
            end do
        end do
    else
        isign_det_orig = 1
        if (ct_det3_real(H_orig) < 0D0) isign_det_orig = -1
        do ip = 1, 6
            perm = perms3(:,ip)
            do s1 = -1, 1, 2
                do s2 = -1, 1, 2
                    do s3 = -1, 1, 2
                        P_try(:,1) = s1 * Pmat(:,perm(1))
                        P_try(:,2) = s2 * Pmat(:,perm(2))
                        P_try(:,3) = s3 * Pmat(:,perm(3))
                        if (isign_det_orig * ct_det3_int(P_try) <= 0) cycle
                        H_try = matmul(H_orig, dble(P_try))
                        do k = 1, 3
                            u_try(:,k) = H_try(:,k) / dsqrt(sum(H_try(:,k)**2))
                        end do
                        sc = 1.0001D0 * dot_product(u_try(:,1), u_orig(:,1)) &
                           + 1.0000D0 * dot_product(u_try(:,2), u_orig(:,2)) &
                           + 1.0002D0 * dot_product(u_try(:,3), u_orig(:,3)) &
                           - 1D-6 * dble(sum(P_try**2))
                        if (sc > best_sc) then
                            best_sc = sc
                            P_best = P_try
                        end if
                    end do
                end do
            end do
        end do
    end if

    Pmat = P_best
    if (present(best_score)) best_score = best_sc
    end subroutine

    subroutine ortho_consider_cand(H_orig, P_cand, ndim, Nmax_in, found_N, bestP_N, bestAng_N, bestLsum_N, bestAlign_N)
    double precision, intent(in) :: H_orig(3,3)
    integer, intent(in) :: P_cand(3,3), ndim, Nmax_in
    logical, intent(inout) :: found_N(Nmax_in)
    integer, intent(inout) :: bestP_N(3,3,Nmax_in)
    double precision, intent(inout) :: bestAng_N(Nmax_in), bestLsum_N(Nmax_in), bestAlign_N(Nmax_in)
    integer :: Ndet, P_ord(3,3)
    double precision :: H_try(3,3), a1, a2, a3, angerr, lsum, align_sc

    Ndet = abs(ct_det3_int(P_cand))
    if (Ndet < 1 .or. Ndet > Nmax_in) return
    H_try = matmul(H_orig, dble(P_cand))
    if (ndim == 2) then
        angerr = abs(vecang_arr(H_try(:,1), H_try(:,2)) - 90D0)
        lsum = dsqrt(sum(H_try(:,1)**2)) + dsqrt(sum(H_try(:,2)**2))
    else
        call ct_cell_angles_3d(H_try, a1, a2, a3, angerr)
        lsum = dsqrt(sum(H_try(:,1)**2)) + dsqrt(sum(H_try(:,2)**2)) + dsqrt(sum(H_try(:,3)**2))
    end if

    if (found_N(Ndet)) then
        if (angerr > bestAng_N(Ndet) + 1D-4) return
        if (abs(angerr - bestAng_N(Ndet)) <= 1D-4 .and. lsum > bestLsum_N(Ndet) + 1D-5) return
    end if

    P_ord = P_cand
    call ortho_orient_P(H_orig, P_ord, ndim, align_sc)
    if (found_N(Ndet)) then
        if (abs(angerr - bestAng_N(Ndet)) <= 1D-4 .and. abs(lsum - bestLsum_N(Ndet)) <= 1D-5) then
            if (align_sc <= bestAlign_N(Ndet) + 1D-9) return
        end if
    end if

    found_N(Ndet) = .true.
    bestP_N(:,:,Ndet) = P_ord
    bestAng_N(Ndet) = angerr
    bestLsum_N(Ndet) = lsum
    bestAlign_N(Ndet) = align_sc
    end subroutine

    subroutine ortho_search_2d(H_orig, Nmax_in, found_N, bestP_N, bestAng_N, bestLsum_N, bestAlign_N)
    double precision, intent(in) :: H_orig(3,3)
    integer, intent(in) :: Nmax_in
    logical, intent(inout) :: found_N(Nmax_in)
    integer, intent(inout) :: bestP_N(3,3,Nmax_in)
    double precision, intent(inout) :: bestAng_N(Nmax_in), bestLsum_N(Nmax_in), bestAlign_N(Nmax_in)
    double precision :: u1(3), u2(3), g11, g12, g22, c1, c2, normA2, x1, x2, vecA(3), vecB(3)
    integer :: Umat2(2,2), Qmat2(2,2), Pmat2(2,2), P3(3,3), Lvec, p1, q1, kN, p2, q2, gtmp
    integer :: p2lo, p2hi, q2lo, q2hi, p2u, q2u, Ndet

    call ct_gauss_2d(H_orig(:,1), H_orig(:,2), u1, u2, Umat2)
    g11 = dot_product(u1, u1)
    g12 = dot_product(u1, u2)
    g22 = dot_product(u2, u2)

    P3 = 0; P3(1:2,1:2) = Umat2; P3(3,3) = 1
    call ortho_consider_cand(H_orig, P3, 2, Nmax_in, found_N, bestP_N, bestAng_N, bestLsum_N, bestAlign_N)

    Lvec = 12
    if (Nmax_in > 32) Lvec = 16

    do p1 = 0, Lvec
        do q1 = -Lvec, Lvec
            if (p1 == 0 .and. q1 /= 1) cycle
            if (p1 > 0 .and. ct_gcd2(p1, q1) /= 1) cycle
            vecA = dble(p1)*u1 + dble(q1)*u2
            normA2 = dot_product(vecA, vecA)
            if (normA2 < 1D-14) cycle
            c1 = dble(p1)*g11 + dble(q1)*g12
            c2 = dble(p1)*g12 + dble(q1)*g22
            do kN = 1, Nmax_in
                x1 = -dble(kN) * c2 / normA2
                x2 =  dble(kN) * c1 / normA2
                if (abs(x1) > 1D4 .or. abs(x2) > 1D4) exit
                p2lo = floor(x1); p2hi = ceiling(x1)
                q2lo = floor(x2); q2hi = ceiling(x2)
                do p2 = p2lo, p2hi
                    do q2 = q2lo, q2hi
                        if (p2 == 0 .and. q2 == 0) cycle
                        gtmp = ct_gcd2(p2, q2)
                        p2u = p2 / gtmp
                        q2u = q2 / gtmp
                        Ndet = abs(p1*q2u - q1*p2u)
                        if (Ndet < 1 .or. Ndet > Nmax_in) cycle
                        vecB = dble(p2u)*u1 + dble(q2u)*u2
                        if (found_N(Ndet)) then
                            if (abs(vecang_arr(vecA, vecB) - 90D0) > bestAng_N(Ndet) + 1D-4) cycle
                        end if
                        Qmat2(1,1) = p1;  Qmat2(2,1) = q1
                        Qmat2(1,2) = p2u; Qmat2(2,2) = q2u
                        Pmat2 = matmul(Umat2, Qmat2)
                        P3 = 0; P3(1:2,1:2) = Pmat2; P3(3,3) = 1
                        call ortho_consider_cand(H_orig, P3, 2, Nmax_in, found_N, bestP_N, bestAng_N, bestLsum_N, bestAlign_N)
                    end do
                end do
            end do
        end do
    end do
    end subroutine

    subroutine ortho_search_3d(H_orig, Nmax_in, found_N, bestP_N, bestAng_N, bestLsum_N, bestAlign_N, &
                               auto_limit_in, eff_tol_in)
    double precision, intent(in) :: H_orig(3,3), eff_tol_in
    integer, intent(in) :: Nmax_in, auto_limit_in
    logical, intent(inout) :: found_N(Nmax_in)
    integer, intent(inout) :: bestP_N(3,3,Nmax_in)
    double precision, intent(inout) :: bestAng_N(Nmax_in), bestLsum_N(Nmax_in), bestAlign_N(Nmax_in)
    double precision :: Hred(3,3), Hred_inv(3,3), H2d(3,3), ang12, ang13, ang23, maxdev_red
    double precision :: tol_pair, sin_tol, cos_ij, ang_ij, ang_ik, ang_jk, angerr
    double precision :: dvec(3), fvec(3), s0, xvec(3), v3(3), v3norm, tol_passes(3)
    integer :: U(3,3), Q3(3,3), P3(3,3), k_orth, i1, i2, Lvec, nvec, maxvec
    integer :: i, j, k, iv, jv, ix, iy, iz, gvec(3), dg, kdet, kmax
    integer :: xlo(3), xhi(3), n3(3), g3, Ndet, ipass
    integer, allocatable :: v_int(:,:), bestP_2d(:,:,:), idx_sort(:)
    logical, allocatable :: found_2d(:)
    double precision, allocatable :: v_cart(:,:), v_unit(:,:), v_len(:), bestAng_2d(:), bestLsum_2d(:), bestAlign_2d(:)

    call ct_lll_3d(H_orig, Hred, U)
    call ortho_consider_cand(H_orig, U, 3, Nmax_in, found_N, bestP_N, bestAng_N, bestLsum_N, bestAlign_N)
    if (found_N(1) .and. bestAng_N(1) <= eff_tol_in) return

    call ct_cell_angles_3d(Hred, ang23, ang13, ang12, maxdev_red)
    k_orth = 0
    if (abs(ang13 - 90D0) <= 1D-2 .and. abs(ang23 - 90D0) <= 1D-2) then
        k_orth = 3; i1 = 1; i2 = 2
    else if (abs(ang12 - 90D0) <= 1D-2 .and. abs(ang23 - 90D0) <= 1D-2) then
        k_orth = 2; i1 = 1; i2 = 3
    else if (abs(ang12 - 90D0) <= 1D-2 .and. abs(ang13 - 90D0) <= 1D-2) then
        k_orth = 1; i1 = 2; i2 = 3
    end if

    if (k_orth /= 0) then
        H2d(:,1) = Hred(:,i1); H2d(:,2) = Hred(:,i2); H2d(:,3) = Hred(:,k_orth)
        allocate(found_2d(Nmax_in), bestP_2d(3,3,Nmax_in), bestAng_2d(Nmax_in), bestLsum_2d(Nmax_in), bestAlign_2d(Nmax_in))
        found_2d = .false.; bestP_2d = 0; bestAng_2d = 999D0; bestLsum_2d = 1D99; bestAlign_2d = -1D99
        call ortho_search_2d(H2d, Nmax_in, found_2d, bestP_2d, bestAng_2d, bestLsum_2d, bestAlign_2d)
        do k = 1, Nmax_in
            if (.not. found_2d(k)) cycle
            Q3 = 0
            Q3(i1,1) = bestP_2d(1,1,k); Q3(i2,1) = bestP_2d(2,1,k)
            Q3(i1,2) = bestP_2d(1,2,k); Q3(i2,2) = bestP_2d(2,2,k)
            Q3(k_orth,3) = 1
            P3 = matmul(U, Q3)
            call ortho_consider_cand(H_orig, P3, 3, Nmax_in, found_N, bestP_N, bestAng_N, bestLsum_N, bestAlign_N)
        end do
        deallocate(found_2d, bestP_2d, bestAng_2d, bestLsum_2d, bestAlign_2d)
        return
    end if

    Lvec = 5
    if (Nmax_in > 32) Lvec = 6
    maxvec = ((2*Lvec + 1)**3) / 2 + 1
    allocate(v_int(3, maxvec), v_cart(3, maxvec), v_unit(3, maxvec), v_len(maxvec), idx_sort(maxvec))
    nvec = 0
    do i = -Lvec, Lvec
        do j = -Lvec, Lvec
            do k = -Lvec, Lvec
                if (i == 0 .and. j == 0 .and. k == 0) cycle
                if (i < 0) cycle
                if (i == 0 .and. j < 0) cycle
                if (i == 0 .and. j == 0 .and. k < 0) cycle
                if (ct_gcd3(i, j, k) /= 1) cycle
                nvec = nvec + 1
                v_int(:,nvec) = (/ i, j, k /)
                v_cart(:,nvec) = dble(i)*Hred(:,1) + dble(j)*Hred(:,2) + dble(k)*Hred(:,3)
                v_len(nvec) = dsqrt(sum(v_cart(:,nvec)**2))
                v_unit(:,nvec) = v_cart(:,nvec) / v_len(nvec)
                idx_sort(nvec) = nvec
            end do
        end do
    end do

    call sortr8(v_len(1:nvec), list=idx_sort(1:nvec))
    block
        integer, allocatable :: vint_tmp(:,:)
        double precision, allocatable :: vcart_tmp(:,:), vunit_tmp(:,:)
        allocate(vint_tmp(3,nvec), vcart_tmp(3,nvec), vunit_tmp(3,nvec))
        do i = 1, nvec
            vint_tmp(:,i)  = v_int(:, idx_sort(i))
            vcart_tmp(:,i) = v_cart(:, idx_sort(i))
            vunit_tmp(:,i) = v_unit(:, idx_sort(i))
        end do
        v_int(:,1:nvec)  = vint_tmp
        v_cart(:,1:nvec) = vcart_tmp
        v_unit(:,1:nvec) = vunit_tmp
        deallocate(vint_tmp, vcart_tmp, vunit_tmp)
    end block

    Hred_inv = invmat_3x3(Hred)
    tol_passes(1) = max(0.05D0, eff_tol_in)
    tol_passes(2) = max(5.0D0, eff_tol_in)
    tol_passes(3) = max(15.0D0, eff_tol_in)

    do ipass = 1, 3
        tol_pair = tol_passes(ipass)
        if (ipass == 2) then
            if (any(found_N(1:min(Nmax_in, auto_limit_in)) .and. &
                    bestAng_N(1:min(Nmax_in, auto_limit_in)) <= eff_tol_in)) exit
            if (tol_passes(2) <= tol_passes(1) + 1D-6) cycle
        else if (ipass == 3) then
            if (any(found_N .and. bestAng_N <= max(5.0D0, eff_tol_in))) exit
            if (tol_passes(3) <= tol_passes(2) + 1D-6) cycle
        end if

        sin_tol = dsin(ang2rad(tol_pair))
        do iv = 1, nvec - 1
            do jv = iv + 1, nvec
                cos_ij = dot_product(v_unit(:,iv), v_unit(:,jv))
                if (abs(cos_ij) > sin_tol) cycle
                ang_ij = abs(rad2ang(dacos(max(-1D0, min(1D0, cos_ij)))) - 90D0)

                gvec(1) = v_int(2,iv)*v_int(3,jv) - v_int(3,iv)*v_int(2,jv)
                gvec(2) = v_int(3,iv)*v_int(1,jv) - v_int(1,iv)*v_int(3,jv)
                gvec(3) = v_int(1,iv)*v_int(2,jv) - v_int(2,iv)*v_int(1,jv)
                dg = ct_gcd3(gvec(1), gvec(2), gvec(3))
                if (dg == 0 .or. dg > Nmax_in) cycle

                call vecprodv(v_cart(:,iv), v_cart(:,jv), dvec)
                fvec = matmul(Hred_inv, dvec)
                s0 = fvec(1)*dble(gvec(1)) + fvec(2)*dble(gvec(2)) + fvec(3)*dble(gvec(3))
                if (abs(s0) < 1D-14) cycle

                kmax = Nmax_in / dg
                do kdet = 1, kmax
                    xvec = (dble(kdet * dg) / s0) * fvec
                    if (maxval(abs(xvec)) > 1D4) exit
                    xlo = floor(xvec); xhi = ceiling(xvec)
                    do ix = xlo(1), xhi(1)
                        do iy = xlo(2), xhi(2)
                            do iz = xlo(3), xhi(3)
                                if (ix == 0 .and. iy == 0 .and. iz == 0) cycle
                                g3 = ct_gcd3(ix, iy, iz)
                                n3 = (/ ix/g3, iy/g3, iz/g3 /)
                                Ndet = abs(n3(1)*gvec(1) + n3(2)*gvec(2) + n3(3)*gvec(3))
                                if (Ndet < 1 .or. Ndet > Nmax_in) cycle
                                if (found_N(Ndet)) then
                                    if (ang_ij > bestAng_N(Ndet) + 1D-4) cycle
                                end if
                                v3 = dble(n3(1))*Hred(:,1) + dble(n3(2))*Hred(:,2) + dble(n3(3))*Hred(:,3)
                                v3norm = dsqrt(sum(v3**2))
                                if (v3norm < 1D-12) cycle
                                ang_ik = abs(rad2ang(dacos(max(-1D0, min(1D0, dot_product(v_unit(:,iv), v3/v3norm))))) - 90D0)
                                if (ang_ik > tol_pair) cycle
                                ang_jk = abs(rad2ang(dacos(max(-1D0, min(1D0, dot_product(v_unit(:,jv), v3/v3norm))))) - 90D0)
                                if (ang_jk > tol_pair) cycle
                                angerr = max(ang_ij, ang_ik, ang_jk)
                                if (found_N(Ndet)) then
                                    if (angerr > bestAng_N(Ndet) + 1D-4) cycle
                                end if
                                Q3(:,1) = v_int(:,iv); Q3(:,2) = v_int(:,jv); Q3(:,3) = n3(:)
                                P3 = matmul(U, Q3)
                                call ortho_consider_cand(H_orig, P3, 3, Nmax_in, &
                                    found_N, bestP_N, bestAng_N, bestLsum_N, bestAlign_N)
                            end do
                        end do
                    end do
                end do
            end do
        end do
    end do

    deallocate(v_int, v_cart, v_unit, v_len, idx_sort)
    end subroutine

    subroutine ortho_apply_and_update(H_orig, Pmat, iforce_ortho_in, strain_pct)
    double precision, intent(in) :: H_orig(3,3)
    integer, intent(in) :: Pmat(3,3), iforce_ortho_in
    double precision, intent(out) :: strain_pct
    double precision :: H_new(3,3), H_aligned(3,3), H_unstrained(3,3), Rmat(3,3)
    double precision :: Fdef(3,3), Cmat(3,3), eigvec(3,3), eigval(3)
    integer :: Nmult

    H_new = matmul(H_orig, dble(Pmat))
    call ct_align_rotmat(H_new, Rmat, H_aligned)

    strain_pct = 0D0
    if (iforce_ortho_in == 1) then
        H_unstrained = H_aligned
        if (ifPBC == 3) then
            H_aligned(1,2) = 0D0; H_aligned(1,3) = 0D0
            H_aligned(2,1) = 0D0; H_aligned(2,3) = 0D0
            H_aligned(3,1) = 0D0; H_aligned(3,2) = 0D0
        else
            H_aligned(1,2) = 0D0; H_aligned(2,1) = 0D0
        end if
        Fdef = matmul(H_aligned, invmat_3x3(H_unstrained))
        Cmat = matmul(transpose(Fdef), Fdef)
        call diagmat(Cmat, eigvec, eigval, 300, 1D-12)
        strain_pct = 100D0 * maxval(abs(dsqrt(max(eigval, 0D0)) - 1D0))
    end if

    call ct_populate_int_cell(H_orig, Pmat, H_new, H_aligned, Nmult)
    call ct_update_pbc_globals(H_aligned, dble(Nmult))
    end subroutine

    !=======================================================================
    ! Mode 2 (Option 30): User-specified transformation matrix
    !=======================================================================

    subroutine mode_cell_transform_custom(itrans)
    integer, intent(out) :: itrans
    double precision :: H_old(3,3), H_new(3,3), H_old_inv(3,3), H_aligned(3,3)
    double precision :: Mrow(3,3), Pmat_r(3,3), Pmat_inv(3,3), Rmat(3,3), detM
    double precision :: rcoord(3), fcoord(3), rnew(3), df(3), dr(3), rowvals(3), exp_natm, pmin(3), pmax(3)
    double precision, allocatable :: f_old(:,:), f_kept(:,:)
    integer, allocatable :: elem_kept(:), src_kept(:)
    integer :: Pmat_i(3,3), Nmult, ncenter_old, iatm, jatm, iok
    integer :: t1, t2, t3, tlo(3), thi(3), nshifts_tot, nkept, maxkept, nelem_conflict
    integer :: idir, i, ierr, ialign
    logical :: is_int_mat, is_dup
    character(len=200) :: line_in
    character(len=10) :: yn_in
    type(atomtype), allocatable :: a_old(:)

    itrans = 0
    call ct_init_and_check(H_old, iok)
    if (iok == 0) return

    write(*,"(/,a)") " New cell vectors are defined by transformation matrix M as:"
    if (ifPBC == 3) then
        write(*,"(a)") "   a' = M11*a + M12*b + M13*c"
        write(*,"(a)") "   b' = M21*a + M22*b + M23*c"
        write(*,"(a)") "   c' = M31*a + M32*b + M33*c"
    else
        write(*,"(a)") "   a' = M11*a + M12*b"
        write(*,"(a)") "   b' = M21*a + M22*b"
    end if
    write(*,"(a)") " Note: Integers, decimals, and fractions (e.g. 1/2, -1/3) are all supported."
    write(*,"(a)") "       Pressing ENTER directly for a row keeps that axis unchanged (e.g. b'=b)."

    Mrow = 0D0
    Mrow(3,3) = 1D0

    do i = 1, ifPBC
        do while (.true.)
            if (ifPBC == 3) then
                if (i == 1) write(*,"(a)") " Input M11, M12, M13 (for a'), e.g. 1, 0, 0  (ENTER: a'=a, ""q"": cancel):"
                if (i == 2) write(*,"(a)") " Input M21, M22, M23 (for b'), e.g. 1, 2, 0  (ENTER: b'=b, ""q"": cancel):"
                if (i == 3) write(*,"(a)") " Input M31, M32, M33 (for c'), e.g. 0, 0, 1  (ENTER: c'=c, ""q"": cancel):"
            else
                if (i == 1) write(*,"(a)") " Input M11, M12 (for a'), e.g. 1, 0  (ENTER: a'=a, ""q"": cancel):"
                if (i == 2) write(*,"(a)") " Input M21, M22 (for b'), e.g. 1, 2  (ENTER: b'=b, ""q"": cancel):"
            end if
            read(*,"(a)") line_in
            call ct_parse_row(line_in, ifPBC, rowvals, ierr)
            if (ierr == -1) then
                write(*,*) "Cancelled."
                return
            else if (ierr == -2) then
                Mrow(i, 1:ifPBC) = 0D0
                Mrow(i, i) = 1D0
                exit
            else if (ierr == 0) then
                Mrow(i, 1:ifPBC) = rowvals(1:ifPBC)
                exit
            else
                write(*,*) "Error: Invalid input format, please input again!"
            end if
        end do
    end do

    Pmat_r = transpose(Mrow)
    detM = ct_det3_real(Pmat_r)
    if (abs(detM) < 1D-10) then
        write(*,"(a)") " Error: The transformation matrix is singular (determinant = 0)!"
        write(*,*) "Press ENTER button to continue"
        read(*,*)
        return
    end if

    if (detM < 0D0) then
        write(*,"(/,a,f10.5,a)") " Warning: Determinant of transformation matrix is negative (", detM, "),"
        write(*,"(a)") "          which reverses the handedness of the cell axes!"
        write(*,"(a)") " Do you still want to proceed? (y/n)"
        read(*,"(a)") yn_in
        yn_in = adjustl(yn_in)
        if (yn_in(1:1)/='y' .and. yn_in(1:1)/='Y') then
            write(*,*) "Cancelled."
            return
        end if
    end if

    write(*,"(/,a)") " Align transformed cell with Cartesian axes (a' along +X, a'b' on XY plane)? (y/n, ENTER=y)"
    read(*,"(a)") yn_in
    yn_in = adjustl(yn_in)
    if (yn_in(1:1)=='n' .or. yn_in(1:1)=='N') then
        ialign = 0
    else
        ialign = 1
    end if

    H_new = matmul(H_old, Pmat_r)
    if (ialign == 1) then
        call ct_align_rotmat(H_new, Rmat, H_aligned)
    else
        H_aligned = H_new
    end if

    is_int_mat = (maxval(abs(Pmat_r - dble(nint(Pmat_r)))) < 1D-8)
    ncenter_old = ncenter

    if (is_int_mat) then
        Pmat_i = nint(Pmat_r)
        call ct_populate_int_cell(H_old, Pmat_i, H_new, H_aligned, Nmult)
        call ct_update_pbc_globals(H_aligned, dble(Nmult))
    else
        H_old_inv = invmat_3x3(H_old)
        Pmat_inv = invmat_3x3(Pmat_r)
        allocate(f_old(3, ncenter_old))
        do iatm = 1, ncenter_old
            rcoord = (/ a(iatm)%x, a(iatm)%y, a(iatm)%z /)
            f_old(:,iatm) = matmul(H_old_inv, rcoord)
            do idir = 1, ifPBC
                f_old(idir,iatm) = f_old(idir,iatm) - floor(f_old(idir,iatm))
                if (abs(f_old(idir,iatm)) < 1D-10 .or. abs(f_old(idir,iatm) - 1D0) < 1D-10) f_old(idir,iatm) = 0D0
            end do
        end do

        tlo = 0; thi = 0
        do idir = 1, ifPBC
            pmin(idir) = min(0D0, Pmat_r(idir,1)) + min(0D0, Pmat_r(idir,2)) + min(0D0, Pmat_r(idir,3))
            pmax(idir) = max(0D0, Pmat_r(idir,1)) + max(0D0, Pmat_r(idir,2)) + max(0D0, Pmat_r(idir,3))
            tlo(idir) = floor(pmin(idir)) - 1
            thi(idir) = ceiling(pmax(idir)) + 1
        end do
        nshifts_tot = (thi(1) - tlo(1) + 1) * (thi(2) - tlo(2) + 1) * (thi(3) - tlo(3) + 1)
        if (nshifts_tot > 1000000) then
            write(*,"(a)") " Error: Transformation matrix entries are too large for fractional cell enumeration!"
            deallocate(f_old)
            write(*,*) "Press ENTER button to continue"
            read(*,*)
            return
        end if

        exp_natm = abs(detM) * dble(ncenter_old)
        maxkept = max(ncenter_old * 4, int(ceiling(exp_natm)) * 4 + 64)
        allocate(f_kept(3, maxkept), elem_kept(maxkept), src_kept(maxkept))
        nkept = 0
        nelem_conflict = 0

        do t1 = tlo(1), thi(1)
            do t2 = tlo(2), thi(2)
                do t3 = tlo(3), thi(3)
                    do iatm = 1, ncenter_old
                        rcoord = f_old(:,iatm) + dble((/ t1, t2, t3 /))
                        fcoord = matmul(Pmat_inv, rcoord)
                        if (any(fcoord(1:ifPBC) < -1D-4 .or. fcoord(1:ifPBC) > 1D0 + 1D-4)) cycle
                        do idir = 1, ifPBC
                            fcoord(idir) = fcoord(idir) - floor(fcoord(idir))
                            if (abs(fcoord(idir)) < 1D-7 .or. abs(fcoord(idir) - 1D0) < 1D-7) fcoord(idir) = 0D0
                        end do
                        is_dup = .false.
                        do jatm = 1, nkept
                            df = fcoord - f_kept(:,jatm)
                            do idir = 1, ifPBC
                                df(idir) = df(idir) - dble(nint(df(idir)))
                            end do
                            dr = matmul(H_new, df)
                            if (sum(dr**2) < 2.5D-3) then
                                is_dup = .true.
                                if (a(iatm)%index /= elem_kept(jatm)) nelem_conflict = nelem_conflict + 1
                                exit
                            end if
                        end do
                        if (is_dup) cycle
                        if (nkept >= maxkept) then
                            block
                                double precision, allocatable :: f_tmp(:,:)
                                integer, allocatable :: e_tmp(:), s_tmp(:)
                                allocate(f_tmp(3, maxkept*2), e_tmp(maxkept*2), s_tmp(maxkept*2))
                                f_tmp(:,1:nkept) = f_kept(:,1:nkept)
                                e_tmp(1:nkept) = elem_kept(1:nkept)
                                s_tmp(1:nkept) = src_kept(1:nkept)
                                call move_alloc(f_tmp, f_kept)
                                call move_alloc(e_tmp, elem_kept)
                                call move_alloc(s_tmp, src_kept)
                                maxkept = maxkept * 2
                            end block
                        end if
                        nkept = nkept + 1
                        f_kept(:,nkept) = fcoord(:)
                        elem_kept(nkept) = a(iatm)%index
                        src_kept(nkept) = iatm
                    end do
                end do
            end do
        end do

        if (nelem_conflict > 0 .or. abs(dble(nkept) - exp_natm) > 1D-3) then
            write(*,*)
            write(*,"(a)") " Warning: This fractional transformation matrix does not preserve the exact"
            write(*,"(a)") "          translational symmetry of the current atomic coordinates!"
            write(*,"(a,f10.3,a,i7)") "          Expected atoms (|det(M)|*N_old):", exp_natm, ", unique atoms found:", nkept
            if (nelem_conflict > 0) then
                write(*,"(a,i7,a)") "          Detected", nelem_conflict, " overlapping site(s) with different element types."
            end if
            write(*,"(a)") " Do you still want to apply this transformation? (y/n)"
            read(*,"(a)") yn_in
            yn_in = adjustl(yn_in)
            if (yn_in(1:1)/='y' .and. yn_in(1:1)/='Y') then
                deallocate(f_old, f_kept, elem_kept, src_kept)
                write(*,*) "Cancelled."
                return
            end if
        end if

        allocate(a_old(ncenter_old))
        a_old = a
        deallocate(a)
        ncenter = nkept
        allocate(a(ncenter))
        do i = 1, ncenter
            rnew = matmul(H_aligned, f_kept(:,i))
            a(i) = a_old(src_kept(i))
            a(i)%x = rnew(1); a(i)%y = rnew(2); a(i)%z = rnew(3)
        end do
        deallocate(a_old, f_old, f_kept, elem_kept, src_kept)
        call ct_update_pbc_globals(H_aligned, abs(detM))
    end if

    call ct_print_trans_summary(Mrow, is_int_mat, ncenter_old, detM, "")
    itrans = 1
    end subroutine

    !!--- Parse a matrix row supporting integers, decimals, and fractions (e.g. "1/2, -0.5, 0")
    !ierr=0: success, =-1: "q" cancel, =-2: blank line (keep axis unchanged), =1: parse error
    subroutine ct_parse_row(str_in, nexpect, vals, ierr)
    character(len=*), intent(in) :: str_in
    integer, intent(in) :: nexpect
    double precision, intent(out) :: vals(3)
    integer, intent(out) :: ierr
    character(len=200) :: buf, tok
    integer :: L, pos, tokstart, tokend, ntok, islash, ios1, ios2, k
    double precision :: rnum, rden

    vals = 0D0
    ierr = 0
    buf = adjustl(str_in)
    if (len_trim(buf) == 0) then
        ierr = -2
        return
    end if
    if (trim(buf) == 'q' .or. trim(buf) == 'Q') then
        ierr = -1
        return
    end if

    L = len_trim(buf)
    do k = 1, L
        if (buf(k:k) == ',' .or. buf(k:k) == char(9)) buf(k:k) = ' '
    end do

    ntok = 0
    pos = 1
    do while (pos <= L)
        do while (pos <= L .and. buf(pos:pos) == ' ')
            pos = pos + 1
        end do
        if (pos > L) exit
        tokstart = pos
        do while (pos <= L .and. buf(pos:pos) /= ' ')
            pos = pos + 1
        end do
        tokend = pos - 1
        ntok = ntok + 1
        if (ntok > nexpect) then
            ierr = 1
            return
        end if
        tok = buf(tokstart:tokend)
        islash = index(tok, '/')
        if (islash > 0) then
            if (islash == 1 .or. islash == len_trim(tok)) then
                ierr = 1
                return
            end if
            read(tok(1:islash-1), *, iostat=ios1) rnum
            read(tok(islash+1:len_trim(tok)), *, iostat=ios2) rden
            if (ios1 /= 0 .or. ios2 /= 0 .or. abs(rden) < 1D-15) then
                ierr = 1
                return
            end if
            vals(ntok) = rnum / rden
        else
            read(tok(1:len_trim(tok)), *, iostat=ios1) vals(ntok)
            if (ios1 /= 0) then
                ierr = 1
                return
            end if
        end if
    end do
    if (ntok /= nexpect) ierr = 1
    end subroutine

    !=======================================================================
    ! Mode 3 (Option 31): Reduce crystal cell to smaller primitive cell
    !=======================================================================

    subroutine mode_find_primcell(itrans)
    integer, intent(out) :: itrans
    double precision, parameter :: default_symprec_A = 0.01D0
    double precision :: H_old(3,3), H_red(3,3), H_red_inv(3,3), H_prim_raw(3,3), H_prim(3,3), H_prim_inv(3,3)
    double precision :: H_aligned(3,3), Rmat(3,3), P_prim_red(3,3), P_tot(3,3), Mrow(3,3)
    double precision :: symprec_A, tol_bohr, tol_init_bohr, t_cand(3), f_sh(3), df(3), dr(3), df_sum(3), rnew(3)
    double precision :: u1(3), u2(3)
    double precision, allocatable :: f_red(:,:), trans_list(:,:), f_prim(:,:), f_merged(:,:)
    integer :: U_init(3,3), U_fin(3,3), Umat2(2,2), Hnf(3,3)
    integer, allocatable :: Amat(:,:), src_merged(:)
    logical, allocatable :: assigned(:)
    integer :: iok, ios, iatm, jatm, katm, matm, idir, i, ncenter_old, n_merged, nmem
    integer :: ele_min, cnt_min, cnt_cur, i_anchor, ntrans, itry, ierr_merge
    integer(kind=8) :: K_act, det_hnf
    logical :: ok_trans, ok_match, ok_group
    character(len=200) :: line_in
    character(len=80) :: lbl
    type(atomtype), allocatable :: a_old(:)

    itrans = 0
    call ct_init_and_check(H_old, iok)
    if (iok == 0) return

    !Ask user for translational symmetry tolerance (ENTER -> recommended default 0.01 A)
    do while (.true.)
        write(*,"(/,a)") " Input Cartesian distance tolerance for detecting translational symmetry (in Angstrom), e.g. 0.01"
        write(*,"(a,f6.4,a)") " If press ENTER button directly, default value (", default_symprec_A, &
            " Angstrom) will be used (""q"" to cancel):"
        read(*,"(a)") line_in
        line_in = adjustl(line_in)
        if (len_trim(line_in) == 0) then
            symprec_A = default_symprec_A
            exit
        else if (trim(line_in) == 'q' .or. trim(line_in) == 'Q') then
            write(*,*) "Cancelled."
            return
        else
            read(line_in, *, iostat=ios) symprec_A
            if (ios == 0 .and. symprec_A > 0D0) exit
            write(*,*) "Error: Please input a positive real number (in Angstrom)!"
        end if
    end do

    tol_init_bohr = symprec_A / b2a

    !Pre-reduce H_old unimodularly (det=+1) so fractional minimum-image distances are well-conditioned
    U_init = 0
    U_init(1,1) = 1; U_init(2,2) = 1; U_init(3,3) = 1
    if (ifPBC == 3) then
        call ct_lll_3d(H_old, H_red, U_init)
    else
        call ct_gauss_2d(H_old(:,1), H_old(:,2), u1, u2, Umat2)
        H_red(:,1) = u1; H_red(:,2) = u2; H_red(:,3) = H_old(:,3)
        U_init(1:2, 1:2) = Umat2
    end if
    H_red_inv = invmat_3x3(H_red)

    allocate(f_red(3, ncenter))
    do iatm = 1, ncenter
        f_red(:,iatm) = matmul(H_red_inv, (/ a(iatm)%x, a(iatm)%y, a(iatm)%z /))
        do idir = 1, ifPBC
            f_red(idir,iatm) = f_red(idir,iatm) - floor(f_red(idir,iatm))
            if (abs(f_red(idir,iatm)) < 1D-10 .or. abs(f_red(idir,iatm) - 1D0) < 1D-10) f_red(idir,iatm) = 0D0
        end do
    end do

    !Choose anchor atom from the chemical element with the fewest atoms in the cell
    cnt_min = ncenter + 1
    ele_min = a(1)%index
    i_anchor = 1
    do iatm = 1, ncenter
        cnt_cur = count(a(:)%index == a(iatm)%index)
        if (cnt_cur < cnt_min) then
            cnt_min = cnt_cur
            ele_min = a(iatm)%index
            i_anchor = iatm
        end if
    end do

    if (cnt_min <= 1) then
        write(*,"(/,a)") " The current cell is already a primitive cell (no smaller periodic cell exists)."
        deallocate(f_red)
        return
    end if

    allocate(trans_list(3, cnt_min), f_prim(3, ncenter), assigned(ncenter))
    allocate(f_merged(3, ncenter), src_merged(ncenter))

    tol_bohr = tol_init_bohr
    ok_group = .false.
    ntrans = 1

    !Search pure translational symmetries; if group closure fails on noisy atoms, tighten tolerance cleanly
    do itry = 1, 15
        ntrans = 0
        do jatm = 1, ncenter
            if (a(jatm)%index /= ele_min) cycle
            if (ifPBC == 2 .and. abs(f_red(3,jatm) - f_red(3,i_anchor)) > tol_bohr) cycle
            t_cand = 0D0
            do idir = 1, ifPBC
                t_cand(idir) = f_red(idir,jatm) - f_red(idir,i_anchor)
                t_cand(idir) = t_cand(idir) - floor(t_cand(idir))
                if (abs(t_cand(idir)) < 1D-10 .or. abs(t_cand(idir) - 1D0) < 1D-10) t_cand(idir) = 0D0
            end do

            !Verify t_cand maps every atom onto an identical element within tol_bohr
            ok_trans = .true.
            do katm = 1, ncenter
                f_sh = f_red(:,katm) + t_cand
                do idir = 1, ifPBC
                    f_sh(idir) = f_sh(idir) - floor(f_sh(idir))
                end do
                ok_match = .false.
                do matm = 1, ncenter
                    if (a(matm)%index /= a(katm)%index) cycle
                    if (ifPBC == 2 .and. abs(f_sh(3) - f_red(3,matm)) > tol_bohr) cycle
                    df = f_sh - f_red(:,matm)
                    do idir = 1, ifPBC
                        df(idir) = df(idir) - dble(nint(df(idir)))
                    end do
                    dr = matmul(H_red, df)
                    if (sum(dr**2) <= tol_bohr**2) then
                        ok_match = .true.
                        exit
                    end if
                end do
                if (.not. ok_match) then
                    ok_trans = .false.
                    exit
                end if
            end do

            if (ok_trans) then
                ntrans = ntrans + 1
                trans_list(:,ntrans) = t_cand(:)
            end if
        end do

        if (ntrans <= 1) then
            ok_group = .true.
            exit
        end if

        !Check group order divides ncenter and K*t_m are exact integers (Lagrange's theorem)
        if (mod(ncenter, ntrans) /= 0) then
            tol_bohr = tol_bohr * 0.7D0
            cycle
        end if
        ok_match = .true.
        do i = 1, ntrans
            do idir = 1, ifPBC
                if (abs(dble(ntrans)*trans_list(idir,i) - dble(nint(dble(ntrans)*trans_list(idir,i)))) > 0.15D0) then
                    ok_match = .false.
                    exit
                end if
            end do
            if (.not. ok_match) exit
        end do
        if (.not. ok_match) then
            tol_bohr = tol_bohr * 0.7D0
            cycle
        end if

        !Build integer lattice matrix [K*I | K*t_1 ... K*t_K] and extract exact HNF primitive basis
        if (allocated(Amat)) deallocate(Amat)
        allocate(Amat(3, 3 + ntrans))
        Amat = 0
        Amat(1,1) = ntrans; Amat(2,2) = ntrans
        if (ifPBC == 3) then
            Amat(3,3) = ntrans
        else
            Amat(3,3) = 1
        end if
        do i = 1, ntrans
            do idir = 1, ifPBC
                Amat(idir, 3 + i) = nint(dble(ntrans) * trans_list(idir, i))
            end do
        end do
        call ct_hnf_3xn(3 + ntrans, Amat, Hnf)
        deallocate(Amat)

        det_hnf = int(Hnf(1,1), 8) * int(Hnf(2,2), 8) * int(Hnf(3,3), 8)
        if (ifPBC == 3) then
            K_act = int(ntrans, 8)**3 / det_hnf
        else
            K_act = int(ntrans, 8)**2 / det_hnf
        end if
        if (K_act /= int(ntrans, 8)) then
            tol_bohr = tol_bohr * 0.7D0
            cycle
        end if

        P_prim_red = 0D0
        P_prim_red(1:ifPBC, 1:ifPBC) = dble(Hnf(1:ifPBC, 1:ifPBC)) / dble(ntrans)
        if (ifPBC == 2) P_prim_red(3,3) = 1D0

        H_prim_raw = matmul(H_red, P_prim_red)

        !Reduce primitive cell basis cleanly (LLL + Minkowski/sign polish in 3D, Gauss + hex polish in 2D)
        call prim_reduce_basis(H_prim_raw, H_old, ifPBC, H_prim, U_fin)

        !Verify exact cluster merging in H_prim: every equivalent group must have exact size ntrans
        H_prim_inv = invmat_3x3(H_prim)
        do iatm = 1, ncenter
            f_prim(:,iatm) = matmul(H_prim_inv, (/ a(iatm)%x, a(iatm)%y, a(iatm)%z /))
            do idir = 1, ifPBC
                f_prim(idir,iatm) = f_prim(idir,iatm) - floor(f_prim(idir,iatm))
            end do
        end do

        assigned = .false.
        n_merged = 0
        ierr_merge = 0
        do iatm = 1, ncenter
            if (assigned(iatm)) cycle
            assigned(iatm) = .true.
            nmem = 1
            df_sum = 0D0
            do jatm = iatm + 1, ncenter
                if (assigned(jatm)) cycle
                if (a(jatm)%index /= a(iatm)%index) cycle
                if (ifPBC == 2 .and. abs(f_prim(3,jatm) - f_prim(3,iatm)) > tol_bohr) cycle
                df = f_prim(:,jatm) - f_prim(:,iatm)
                do idir = 1, ifPBC
                    df(idir) = df(idir) - dble(nint(df(idir)))
                end do
                dr = matmul(H_prim, df)
                if (sum(dr**2) <= (1.5D0 * tol_bohr)**2) then
                    assigned(jatm) = .true.
                    nmem = nmem + 1
                    df_sum = df_sum + df
                end if
            end do
            if (nmem /= ntrans) then
                ierr_merge = 1
                exit
            end if
            n_merged = n_merged + 1
            f_merged(:,n_merged) = f_prim(:,iatm) + df_sum / dble(ntrans)
            do idir = 1, ifPBC
                f_merged(idir,n_merged) = f_merged(idir,n_merged) - floor(f_merged(idir,n_merged))
                if (abs(f_merged(idir,n_merged)) < 1D-10 .or. abs(f_merged(idir,n_merged) - 1D0) < 1D-10) &
                    f_merged(idir,n_merged) = 0D0
            end do
            src_merged(n_merged) = iatm
        end do

        if (ierr_merge == 0 .and. n_merged * ntrans == ncenter) then
            ok_group = .true.
            exit
        else
            tol_bohr = tol_bohr * 0.7D0
        end if
    end do

    if (.not. ok_group .or. ntrans <= 1) then
        write(*,"(/,a,f8.5,a)") " The current cell is already a primitive cell (cannot be reduced within tolerance", &
            symprec_A, " Angstrom)."
        deallocate(f_red, trans_list, f_prim, assigned, f_merged, src_merged)
        return
    end if

    if (tol_bohr < tol_init_bohr * 0.99D0) then
        write(*,"(/,a,f8.5,a)") " Note: Tolerance was automatically refined to", tol_bohr*b2a, &
            " Angstrom to ensure exact translational group closure."
    end if

    !Compute total transformation matrix M = (U_init * P_prim_red * U_fin)^T
    P_tot = matmul(matmul(dble(U_init), P_prim_red), dble(U_fin))
    Mrow = transpose(P_tot)

    !Align primitive cell rigidly to Cartesian axes (+X, XY plane, +Z)
    call ct_align_rotmat(H_prim, Rmat, H_aligned)

    ncenter_old = ncenter
    allocate(a_old(ncenter_old))
    a_old = a
    deallocate(a)
    ncenter = n_merged
    allocate(a(ncenter))
    do i = 1, ncenter
        rnew = matmul(H_aligned, f_merged(:,i))
        a(i) = a_old(src_merged(i))
        a(i)%x = rnew(1); a(i)%y = rnew(2); a(i)%z = rnew(3)
    end do
    deallocate(a_old, f_red, trans_list, f_prim, assigned, f_merged, src_merged)

    call ct_update_pbc_globals(H_aligned, 1D0 / dble(ntrans))
    if (ifPBC == 3) then
        write(lbl,"(' Cell volume reduction factor:',i4)") ntrans
    else
        write(lbl,"(' Cell area reduction factor:  ',i4)") ntrans
    end if
    call ct_print_trans_summary(Mrow, .false., ncenter_old, 1D0 / dble(ntrans), lbl)
    itrans = 1
    end subroutine

    !!--- Reduce primitive lattice basis (LLL + Minkowski polish + standard acute/obtuse & hexagonal convention)
    subroutine prim_reduce_basis(H_raw, H_orig, ndim, H_out, U_out)
    double precision, intent(in) :: H_raw(3,3), H_orig(3,3)
    integer, intent(in) :: ndim
    double precision, intent(out) :: H_out(3,3)
    integer, intent(out) :: U_out(3,3)
    integer :: Umat2(2,2), i, j, k, s1, s2, iter, ip, itmp(3), signs4(3,4), best_s(3)
    double precision :: u1(3), u2(3), nrm_orig(3), nrm_new(3), vtry(3), vtmp(3), len2(3)
    double precision :: a1, a2, a3, tmpdev, d12, d13, d23, prod_d, gam
    logical :: changed

    U_out = 0
    U_out(1,1) = 1; U_out(2,2) = 1; U_out(3,3) = 1

    if (ndim == 2) then
        call ct_gauss_2d(H_raw(:,1), H_raw(:,2), u1, u2, Umat2)
        call vecprodv(H_orig(:,1), H_orig(:,2), nrm_orig)
        call vecprodv(u1, u2, nrm_new)
        if (dot_product(nrm_new, nrm_orig) < 0D0) then
            u2 = -u2
            Umat2(:,2) = -Umat2(:,2)
        end if
        !Standard 2D hexagonal convention: prefer gamma = 120 deg when |a| = |b| and gamma = 60 deg
        gam = vecang_arr(u1, u2)
        if (abs(dsqrt(sum(u1**2)) - dsqrt(sum(u2**2))) < 1D-3 .and. abs(gam - 60D0) < 0.1D0) then
            u2 = u2 - u1
            Umat2(:,2) = Umat2(:,2) - Umat2(:,1)
        end if
        H_out(:,1) = u1; H_out(:,2) = u2; H_out(:,3) = H_raw(:,3)
        U_out(1:2, 1:2) = Umat2
        return
    end if

    call ct_lll_3d(H_raw, H_out, U_out)

    !Greedy 3D Minkowski short-vector polish
    do iter = 1, 50
        changed = .false.
        do i = 1, 3
            len2(i) = dot_product(H_out(:,i), H_out(:,i))
        end do
        do i = 1, 3
            do j = 1, 3
                if (j == i) cycle
                do s1 = -1, 1, 2
                    vtry = H_out(:,i) + dble(s1)*H_out(:,j)
                    if (dot_product(vtry, vtry) < len2(i) - 1D-10*len2(i)) then
                        H_out(:,i) = vtry
                        U_out(:,i) = U_out(:,i) + s1*U_out(:,j)
                        len2(i) = dot_product(vtry, vtry)
                        changed = .true.
                    end if
                end do
            end do
            do j = 1, 3
                if (j == i) cycle
                k = 6 - i - j
                if (k <= j) cycle
                do s1 = -1, 1, 2
                    do s2 = -1, 1, 2
                        vtry = H_out(:,i) + dble(s1)*H_out(:,j) + dble(s2)*H_out(:,k)
                        if (dot_product(vtry, vtry) < len2(i) - 1D-10*len2(i)) then
                            H_out(:,i) = vtry
                            U_out(:,i) = U_out(:,i) + s1*U_out(:,j) + s2*U_out(:,k)
                            len2(i) = dot_product(vtry, vtry)
                            changed = .true.
                        end if
                    end do
                end do
            end do
        end do
        if (.not. changed) exit
    end do

    !Sort vectors from shortest to longest and ensure right-handed det(H_out) > 0
    do i = 1, 2
        do j = i + 1, 3
            if (dot_product(H_out(:,j), H_out(:,j)) < dot_product(H_out(:,i), H_out(:,i)) - 1D-10) then
                vtmp = H_out(:,i); H_out(:,i) = H_out(:,j); H_out(:,j) = vtmp
                itmp = U_out(:,i); U_out(:,i) = U_out(:,j); U_out(:,j) = itmp
            end if
        end do
    end do
    if (ct_det3_real(H_out) < 0D0) then
        H_out(:,3) = -H_out(:,3)
        U_out(:,3) = -U_out(:,3)
    end if

    !Standard Niggli Type I (all acute) / Type II (all obtuse) sign choice preserving right-handedness
    signs4 = reshape((/ 1,1,1, 1,-1,-1, -1,1,-1, -1,-1,1 /), (/ 3, 4 /))
    d23 = dot_product(H_out(:,2), H_out(:,3))
    d13 = dot_product(H_out(:,1), H_out(:,3))
    d12 = dot_product(H_out(:,1), H_out(:,2))
    prod_d = d23 * d13 * d12
    best_s = (/ 1, 1, 1 /)
    do ip = 1, 4
        if (prod_d > 1D-12) then
            if (signs4(2,ip)*signs4(3,ip)*d23 >= -1D-10 .and. &
                signs4(1,ip)*signs4(3,ip)*d13 >= -1D-10 .and. &
                signs4(1,ip)*signs4(2,ip)*d12 >= -1D-10) then
                best_s = signs4(:,ip); exit
            end if
        else
            if (signs4(2,ip)*signs4(3,ip)*d23 <= 1D-10 .and. &
                signs4(1,ip)*signs4(3,ip)*d13 <= 1D-10 .and. &
                signs4(1,ip)*signs4(2,ip)*d12 <= 1D-10) then
                best_s = signs4(:,ip); exit
            end if
        end if
    end do
    do i = 1, 3
        H_out(:,i) = dble(best_s(i)) * H_out(:,i)
        U_out(:,i) = best_s(i) * U_out(:,i)
    end do

    !If hexagonal primitive cell has unique axis not in slot 3, place unique axis in slot 3 and set gamma = 120 deg
    call ct_cell_angles_3d(H_out, a1, a2, a3, tmpdev)
    if (abs(a2 - 90D0) < 0.1D0 .and. abs(a3 - 90D0) < 0.1D0 .and. &
        abs(dsqrt(sum(H_out(:,2)**2)) - dsqrt(sum(H_out(:,3)**2))) < 1D-3 .and. &
        (abs(a1 - 60D0) < 0.1D0 .or. abs(a1 - 120D0) < 0.1D0)) then
        !Axis 1 is unique c-axis -> cyclic shift (2, 3, 1)
        H_out = H_out(:, (/ 2, 3, 1 /))
        U_out = U_out(:, (/ 2, 3, 1 /))
    else if (abs(a1 - 90D0) < 0.1D0 .and. abs(a3 - 90D0) < 0.1D0 .and. &
        abs(dsqrt(sum(H_out(:,1)**2)) - dsqrt(sum(H_out(:,3)**2))) < 1D-3 .and. &
        (abs(a2 - 60D0) < 0.1D0 .or. abs(a2 - 120D0) < 0.1D0)) then
        !Axis 2 is unique c-axis -> cyclic shift (3, 1, 2)
        H_out = H_out(:, (/ 3, 1, 2 /))
        U_out = U_out(:, (/ 3, 1, 2 /))
    end if
    call ct_cell_angles_3d(H_out, a1, a2, a3, tmpdev)
    if (abs(a1 - 90D0) < 0.1D0 .and. abs(a2 - 90D0) < 0.1D0 .and. &
        abs(dsqrt(sum(H_out(:,1)**2)) - dsqrt(sum(H_out(:,2)**2))) < 1D-3 .and. abs(a3 - 60D0) < 0.1D0) then
        H_out(:,2) = H_out(:,2) - H_out(:,1)
        U_out(:,2) = U_out(:,2) - U_out(:,1)
    end if
    end subroutine

    !=======================================================================
    ! Mode 4 (Option 32): Cleave surface slab with specified Miller index
    !=======================================================================

    !!--- Extended Euclidean algorithm: returns g = gcd(|a|,|b|) >= 0 and (x,y) with a*x + b*y = g
    pure subroutine ct_extgcd(a_in, b_in, g, x, y)
    integer, intent(in) :: a_in, b_in
    integer, intent(out) :: g, x, y
    integer :: r0, r1, s0, s1, t0, t1, q, tmp

    r0 = abs(a_in); r1 = abs(b_in)
    s0 = 1; s1 = 0
    t0 = 0; t1 = 1
    do while (r1 /= 0)
        q = r0 / r1
        tmp = r0 - q * r1; r0 = r1; r1 = tmp
        tmp = s0 - q * s1; s0 = s1; s1 = tmp
        tmp = t0 - q * t1; t0 = t1; t1 = tmp
    end do
    g = r0
    x = s0
    if (a_in < 0) x = -x
    y = t0
    if (b_in < 0) y = -y
    end subroutine

    !!--- Parse Miller index string: 3 integers (h k l) or 4-index hexagonal Bravais-Miller (h k i l, h+k+i=0)
    !ierr=0: success, =-1: cancelled ("q"), =1: invalid syntax, =2: (0,0,0), =3: h+k+i/=0
    subroutine slab_parse_miller(str_in, h, k, l, ierr)
    character(len=*), intent(in) :: str_in
    integer, intent(out) :: h, k, l, ierr
    character(len=200) :: buf, tok
    integer :: Llen, pos, tokstart, tokend, ntok, vals(4), ios, ic

    h = 0; k = 0; l = 0; ierr = 0
    buf = adjustl(str_in)
    if (len_trim(buf) == 0) then
        ierr = 1
        return
    end if
    if (trim(buf) == 'q' .or. trim(buf) == 'Q') then
        ierr = -1
        return
    end if

    Llen = len_trim(buf)
    do ic = 1, Llen
        if (buf(ic:ic) == ',' .or. buf(ic:ic) == char(9) .or. &
            buf(ic:ic) == '(' .or. buf(ic:ic) == ')' .or. &
            buf(ic:ic) == '[' .or. buf(ic:ic) == ']') buf(ic:ic) = ' '
    end do

    ntok = 0
    pos = 1
    do while (pos <= Llen)
        do while (pos <= Llen .and. buf(pos:pos) == ' ')
            pos = pos + 1
        end do
        if (pos > Llen) exit
        tokstart = pos
        do while (pos <= Llen .and. buf(pos:pos) /= ' ')
            pos = pos + 1
        end do
        tokend = pos - 1
        ntok = ntok + 1
        if (ntok > 4) then
            ierr = 1
            return
        end if
        tok = buf(tokstart:tokend)
        read(tok(1:len_trim(tok)), *, iostat=ios) vals(ntok)
        if (ios /= 0) then
            ierr = 1
            return
        end if
    end do

    if (ntok == 3) then
        h = vals(1); k = vals(2); l = vals(3)
    else if (ntok == 4) then
        if (vals(1) + vals(2) + vals(3) /= 0) then
            ierr = 3
            return
        end if
        h = vals(1); k = vals(2); l = vals(4)
    else
        ierr = 1
        return
    end if

    if (h == 0 .and. k == 0 .and. l == 0) then
        ierr = 2
        return
    end if
    end subroutine

    !!--- Format compact chemical formula string from element atomic numbers (sorted by descending Z)
    subroutine slab_format_formula(natm_in, elem_in, formula_out)
    integer, intent(in) :: natm_in, elem_in(natm_in)
    character(len=*), intent(out) :: formula_out
    integer :: iele, cnt
    character(len=16) :: numstr
    character(len=4) :: ename

    formula_out = ""
    do iele = nelesupp, 0, -1
        cnt = count(elem_in(1:natm_in) == iele)
        if (cnt <= 0) cycle
        ename = adjustl(ind2name(iele))
        write(numstr, "(i0)") cnt
        if (len_trim(formula_out) == 0) then
            formula_out = trim(ename)//trim(numstr)
        else
            formula_out = trim(formula_out)//" "//trim(ename)//trim(numstr)
        end if
    end do
    if (len_trim(formula_out) == 0) formula_out = "(none)"
    end subroutine

    !!--- Check whether two atom-element arrays have identical stoichiometry (exact element ratio)
    logical function slab_is_stoichiometric(n1, elem1, n2, elem2)
    integer, intent(in) :: n1, elem1(n1), n2, elem2(n2)
    integer :: iele, c1, c2, g1, g2
    integer :: r1(0:nelesupp), r2(0:nelesupp)

    g1 = 0; g2 = 0
    do iele = 0, nelesupp
        c1 = count(elem1(1:n1) == iele)
        c2 = count(elem2(1:n2) == iele)
        r1(iele) = c1
        r2(iele) = c2
        if (c1 > 0) g1 = ct_gcd2(g1, c1)
        if (c2 > 0) g2 = ct_gcd2(g2, c2)
    end do
    if (g1 == 0 .or. g2 == 0) then
        slab_is_stoichiometric = .false.
        return
    end if
    slab_is_stoichiometric = all(r1 / g1 == r2 / g2)
    end function

    !!--- Non-destructive 3D primitive cell detection returning exact integer Q_int = ntrans * P_prim
    subroutine slab_detect_primcell(H_old, symprec_A, ntrans, Q_int, H_prim, f_prim_out, src_out, n_prim)
    double precision, intent(in) :: H_old(3,3), symprec_A
    integer, intent(out) :: ntrans, n_prim
    integer(kind=8), intent(out) :: Q_int(3,3)
    double precision, intent(out) :: H_prim(3,3)
    double precision, allocatable, intent(out) :: f_prim_out(:,:)
    integer, allocatable, intent(out) :: src_out(:)
    double precision :: H_red(3,3), H_red_inv(3,3), H_prim_raw(3,3), H_prim_inv(3,3)
    double precision :: P_prim_red(3,3), tol_bohr, t_cand(3), f_sh(3), df(3), dr(3), df_sum(3)
    double precision, allocatable :: f_red(:,:), trans_list(:,:), f_prim(:,:), f_merged(:,:)
    integer :: U_init(3,3), U_fin(3,3), Hnf(3,3)
    integer, allocatable :: Amat(:,:), src_merged(:)
    logical, allocatable :: assigned(:)
    integer :: iatm, jatm, katm, matm, idir, i, n_merged, nmem
    integer :: ele_min, cnt_min, cnt_cur, i_anchor, itry, ierr_merge
    integer(kind=8) :: K_act, det_hnf
    logical :: ok_trans, ok_match, ok_group

    ntrans = 1
    Q_int = 0_8
    Q_int(1,1) = 1_8; Q_int(2,2) = 1_8; Q_int(3,3) = 1_8
    H_prim = H_old
    n_prim = ncenter

    call ct_lll_3d(H_old, H_red, U_init)
    H_red_inv = invmat_3x3(H_red)

    allocate(f_red(3, ncenter))
    do iatm = 1, ncenter
        f_red(:,iatm) = matmul(H_red_inv, (/ a(iatm)%x, a(iatm)%y, a(iatm)%z /))
        do idir = 1, 3
            f_red(idir,iatm) = f_red(idir,iatm) - floor(f_red(idir,iatm))
            if (abs(f_red(idir,iatm)) < 1D-10 .or. abs(f_red(idir,iatm) - 1D0) < 1D-10) f_red(idir,iatm) = 0D0
        end do
    end do

    cnt_min = ncenter + 1
    ele_min = a(1)%index
    i_anchor = 1
    do iatm = 1, ncenter
        cnt_cur = count(a(:)%index == a(iatm)%index)
        if (cnt_cur < cnt_min) then
            cnt_min = cnt_cur
            ele_min = a(iatm)%index
            i_anchor = iatm
        end if
    end do

    if (cnt_min <= 1) then
        allocate(f_prim_out(3, ncenter), src_out(ncenter))
        H_prim_inv = invmat_3x3(H_old)
        do iatm = 1, ncenter
            f_prim_out(:,iatm) = matmul(H_prim_inv, (/ a(iatm)%x, a(iatm)%y, a(iatm)%z /))
            do idir = 1, 3
                f_prim_out(idir,iatm) = f_prim_out(idir,iatm) - floor(f_prim_out(idir,iatm))
                if (abs(f_prim_out(idir,iatm)) < 1D-10 .or. abs(f_prim_out(idir,iatm) - 1D0) < 1D-10) f_prim_out(idir,iatm) = 0D0
            end do
            src_out(iatm) = iatm
        end do
        deallocate(f_red)
        return
    end if

    allocate(trans_list(3, cnt_min), f_prim(3, ncenter), assigned(ncenter))
    allocate(f_merged(3, ncenter), src_merged(ncenter))

    tol_bohr = symprec_A / b2a
    ok_group = .false.
    ntrans = 1

    do itry = 1, 15
        ntrans = 0
        do jatm = 1, ncenter
            if (a(jatm)%index /= ele_min) cycle
            do idir = 1, 3
                t_cand(idir) = f_red(idir,jatm) - f_red(idir,i_anchor)
                t_cand(idir) = t_cand(idir) - floor(t_cand(idir))
                if (abs(t_cand(idir)) < 1D-10 .or. abs(t_cand(idir) - 1D0) < 1D-10) t_cand(idir) = 0D0
            end do

            ok_trans = .true.
            do katm = 1, ncenter
                f_sh = f_red(:,katm) + t_cand
                do idir = 1, 3
                    f_sh(idir) = f_sh(idir) - floor(f_sh(idir))
                end do
                ok_match = .false.
                do matm = 1, ncenter
                    if (a(matm)%index /= a(katm)%index) cycle
                    df = f_sh - f_red(:,matm)
                    do idir = 1, 3
                        df(idir) = df(idir) - dble(nint(df(idir)))
                    end do
                    dr = matmul(H_red, df)
                    if (sum(dr**2) <= tol_bohr**2) then
                        ok_match = .true.
                        exit
                    end if
                end do
                if (.not. ok_match) then
                    ok_trans = .false.
                    exit
                end if
            end do

            if (ok_trans) then
                ntrans = ntrans + 1
                trans_list(:,ntrans) = t_cand(:)
            end if
        end do

        if (ntrans <= 1) then
            ok_group = .true.
            exit
        end if

        if (mod(ncenter, ntrans) /= 0) then
            tol_bohr = tol_bohr * 0.7D0
            cycle
        end if
        ok_match = .true.
        do i = 1, ntrans
            do idir = 1, 3
                if (abs(dble(ntrans)*trans_list(idir,i) - dble(nint(dble(ntrans)*trans_list(idir,i)))) > 0.15D0) then
                    ok_match = .false.
                    exit
                end if
            end do
            if (.not. ok_match) exit
        end do
        if (.not. ok_match) then
            tol_bohr = tol_bohr * 0.7D0
            cycle
        end if

        if (allocated(Amat)) deallocate(Amat)
        allocate(Amat(3, 3 + ntrans))
        Amat = 0
        Amat(1,1) = ntrans; Amat(2,2) = ntrans; Amat(3,3) = ntrans
        do i = 1, ntrans
            do idir = 1, 3
                Amat(idir, 3 + i) = nint(dble(ntrans) * trans_list(idir, i))
            end do
        end do
        call ct_hnf_3xn(3 + ntrans, Amat, Hnf)
        deallocate(Amat)

        det_hnf = int(Hnf(1,1), 8) * int(Hnf(2,2), 8) * int(Hnf(3,3), 8)
        K_act = int(ntrans, 8)**3 / det_hnf
        if (K_act /= int(ntrans, 8)) then
            tol_bohr = tol_bohr * 0.7D0
            cycle
        end if

        P_prim_red = dble(Hnf) / dble(ntrans)
        H_prim_raw = matmul(H_red, P_prim_red)
        call prim_reduce_basis(H_prim_raw, H_old, 3, H_prim, U_fin)

        H_prim_inv = invmat_3x3(H_prim)
        do iatm = 1, ncenter
            f_prim(:,iatm) = matmul(H_prim_inv, (/ a(iatm)%x, a(iatm)%y, a(iatm)%z /))
            do idir = 1, 3
                f_prim(idir,iatm) = f_prim(idir,iatm) - floor(f_prim(idir,iatm))
            end do
        end do

        assigned = .false.
        n_merged = 0
        ierr_merge = 0
        do iatm = 1, ncenter
            if (assigned(iatm)) cycle
            assigned(iatm) = .true.
            nmem = 1
            df_sum = 0D0
            do jatm = iatm + 1, ncenter
                if (assigned(jatm)) cycle
                if (a(jatm)%index /= a(iatm)%index) cycle
                df = f_prim(:,jatm) - f_prim(:,iatm)
                do idir = 1, 3
                    df(idir) = df(idir) - dble(nint(df(idir)))
                end do
                dr = matmul(H_prim, df)
                if (sum(dr**2) <= (1.5D0 * tol_bohr)**2) then
                    assigned(jatm) = .true.
                    nmem = nmem + 1
                    df_sum = df_sum + df
                end if
            end do
            if (nmem /= ntrans) then
                ierr_merge = 1
                exit
            end if
            n_merged = n_merged + 1
            f_merged(:,n_merged) = f_prim(:,iatm) + df_sum / dble(ntrans)
            do idir = 1, 3
                f_merged(idir,n_merged) = f_merged(idir,n_merged) - floor(f_merged(idir,n_merged))
                if (abs(f_merged(idir,n_merged)) < 1D-10 .or. abs(f_merged(idir,n_merged) - 1D0) < 1D-10) &
                    f_merged(idir,n_merged) = 0D0
            end do
            src_merged(n_merged) = iatm
        end do

        if (ierr_merge == 0 .and. n_merged * ntrans == ncenter) then
            ok_group = .true.
            exit
        else
            tol_bohr = tol_bohr * 0.7D0
        end if
    end do

    if (ok_group .and. ntrans > 1) then
        Q_int = matmul(matmul(int(U_init, 8), int(Hnf, 8)), int(U_fin, 8))
        n_prim = n_merged
        allocate(f_prim_out(3, n_prim), src_out(n_prim))
        f_prim_out(:,1:n_prim) = f_merged(:,1:n_prim)
        src_out(1:n_prim) = src_merged(1:n_prim)
    else
        ntrans = 1
        Q_int = 0_8
        Q_int(1,1) = 1_8; Q_int(2,2) = 1_8; Q_int(3,3) = 1_8
        H_prim = H_old
        n_prim = ncenter
        allocate(f_prim_out(3, n_prim), src_out(n_prim))
        H_prim_inv = invmat_3x3(H_old)
        do iatm = 1, ncenter
            f_prim_out(:,iatm) = matmul(H_prim_inv, (/ a(iatm)%x, a(iatm)%y, a(iatm)%z /))
            do idir = 1, 3
                f_prim_out(idir,iatm) = f_prim_out(idir,iatm) - floor(f_prim_out(idir,iatm))
                if (abs(f_prim_out(idir,iatm)) < 1D-10 .or. abs(f_prim_out(idir,iatm) - 1D0) < 1D-10) f_prim_out(idir,iatm) = 0D0
            end do
            src_out(iatm) = iatm
        end do
    end if

    deallocate(f_red, trans_list, f_prim, assigned, f_merged, src_merged)
    end subroutine

    !!--- Construct exact right-handed oriented bulk basis [u1, u2, v3] for coprime (h,k,l)
    !u1, u2 span the (hkl) plane (2D Gauss-reduced + hexagonal 120 deg convention), (u1 x u2).n_hat > 0
    !v3 satisfies h.p3 = +1 (minimum interplanar step d_hkl) and is reduced modulo (u1, u2) for minimal tilt
    subroutine slab_miller_basis(h_in, k_in, l_in, H_base, P_hkl, H_orient, d_hkl, n_hat)
    integer, intent(in) :: h_in, k_in, l_in
    double precision, intent(in) :: H_base(3,3)
    integer, intent(out) :: P_hkl(3,3)
    double precision, intent(out) :: H_orient(3,3), d_hkl, n_hat(3)
    double precision :: H_inv(3,3), gvec(3), gnorm, u1(3), u2(3), v3(3), u1r(3), u2r(3), c12(3)
    double precision :: G11, G12, G22, detG, r1, r2, gam, len1, len2, vtry(3), bestn2, tn2
    integer :: ig12, ig123, x1, y1, q, z3, Umat2(2,2), P2_tmp(3,2), p_tmp(3), m1, m2, dm1, dm2, bm1, bm2

    H_inv = invmat_3x3(H_base)
    gvec = matmul(transpose(H_inv), dble((/ h_in, k_in, l_in /)))
    gnorm = dsqrt(sum(gvec**2))
    d_hkl = 1D0 / gnorm
    n_hat = gvec / gnorm

    !Step 1: Bezout unimodular basis with h.p1=0, h.p2=0, h.p3=+1, det(P_hkl)=+1
    ig12 = ct_gcd2(h_in, k_in)
    if (ig12 == 0) then
        P_hkl(:,1) = (/ 1, 0, 0 /)
        P_hkl(:,2) = (/ 0, l_in, 0 /)
        P_hkl(:,3) = (/ 0, 0, l_in /)
    else
        call ct_extgcd(h_in, k_in, ig12, x1, y1)
        call ct_extgcd(ig12, l_in, ig123, q, z3)
        P_hkl(:,1) = (/ -k_in / ig12, h_in / ig12, 0 /)
        P_hkl(:,2) = (/ -l_in * x1, -l_in * y1, ig12 /)
        P_hkl(:,3) = (/ q * x1, q * y1, z3 /)
    end if

    !Step 2: 2D Gauss reduction of surface vectors u1, u2
    u1 = matmul(H_base, dble(P_hkl(:,1)))
    u2 = matmul(H_base, dble(P_hkl(:,2)))
    call ct_gauss_2d(u1, u2, u1r, u2r, Umat2)
    P2_tmp = matmul(P_hkl(:,1:2), Umat2)
    P_hkl(:,1:2) = P2_tmp
    u1 = matmul(H_base, dble(P_hkl(:,1)))
    u2 = matmul(H_base, dble(P_hkl(:,2)))

    !Step 3: Guarantee (u1 x u2) points along outward normal +n_hat
    call vecprodv(u1, u2, c12)
    if (dot_product(c12, n_hat) < 0D0) then
        p_tmp = P_hkl(:,1); P_hkl(:,1) = P_hkl(:,2); P_hkl(:,2) = p_tmp
        u1 = matmul(H_base, dble(P_hkl(:,1)))
        u2 = matmul(H_base, dble(P_hkl(:,2)))
    end if

    !Step 4: Standard hexagonal surface convention (|u1|=|u2|, gamma=60 deg -> gamma=120 deg)
    len1 = dsqrt(sum(u1**2))
    len2 = dsqrt(sum(u2**2))
    gam = vecang_arr(u1, u2)
    if (abs(len1 - len2) < 1D-3 * max(len1, 1D0) .and. abs(gam - 60D0) < 0.1D0) then
        P_hkl(:,2) = P_hkl(:,2) - P_hkl(:,1)
        u2 = matmul(H_base, dble(P_hkl(:,2)))
    end if

    !Step 5: Reduce v3 modulo (u1, u2) to minimize tilt from surface normal
    v3 = matmul(H_base, dble(P_hkl(:,3)))
    G11 = dot_product(u1, u1)
    G12 = dot_product(u1, u2)
    G22 = dot_product(u2, u2)
    detG = G11 * G22 - G12 * G12
    if (abs(detG) > 1D-16) then
        r1 = dot_product(u1, v3)
        r2 = dot_product(u2, v3)
        m1 = nint((G22 * r1 - G12 * r2) / detG)
        m2 = nint((-G12 * r1 + G11 * r2) / detG)
        P_hkl(:,3) = P_hkl(:,3) - m1 * P_hkl(:,1) - m2 * P_hkl(:,2)
        v3 = matmul(H_base, dble(P_hkl(:,3)))
        bestn2 = dot_product(v3, v3)
        bm1 = 0; bm2 = 0
        do dm1 = -1, 1
            do dm2 = -1, 1
                if (dm1 == 0 .and. dm2 == 0) cycle
                vtry = v3 - dble(dm1)*u1 - dble(dm2)*u2
                tn2 = dot_product(vtry, vtry)
                if (tn2 < bestn2 - 1D-12 * max(bestn2, 1D0)) then
                    bestn2 = tn2
                    bm1 = dm1; bm2 = dm2
                end if
            end do
        end do
        if (bm1 /= 0 .or. bm2 /= 0) then
            P_hkl(:,3) = P_hkl(:,3) - bm1 * P_hkl(:,1) - bm2 * P_hkl(:,2)
            v3 = matmul(H_base, dble(P_hkl(:,3)))
        end if
    end if

    H_orient(:,1) = u1
    H_orient(:,2) = u2
    H_orient(:,3) = v3
    end subroutine

    !!--- Find smallest exact orthogonal 2D surface supercell (|gamma - 90| <= 0.05 deg, 1 <= det <= 12)
    subroutine slab_find_ortho_2d(u1, u2, P2_orth, N_orth, found_orth)
    double precision, intent(in) :: u1(3), u2(3)
    integer, intent(out) :: P2_orth(2,2), N_orth
    logical, intent(out) :: found_orth
    integer, parameter :: max_c = 6, max_det = 12, max_vec = 200
    double precision, parameter :: ang_tol = 0.05D0
    integer :: m1, m2, nvec, i, j, dval, best_det, c1(2), c2(2), Ptry(2,2), itmp(2)
    integer :: vec_idx(2, max_vec)
    double precision :: vec_xyz(3, max_vec), vec_len(max_vec), gam, angdev, lsum, best_lsum

    P2_orth = reshape((/ 1, 0, 0, 1 /), (/ 2, 2 /))
    N_orth = 1
    found_orth = .false.

    gam = vecang_arr(u1, u2)
    if (abs(gam - 90D0) <= ang_tol) then
        found_orth = .true.
        return
    end if

    nvec = 0
    do m1 = -max_c, max_c
        do m2 = -max_c, max_c
            if (m1 == 0 .and. m2 == 0) cycle
            if (ct_gcd2(m1, m2) /= 1) cycle
            !Keep canonical half-plane to avoid redundant +/- pairs
            if (m1 < 0 .or. (m1 == 0 .and. m2 < 0)) cycle
            if (nvec >= max_vec) exit
            nvec = nvec + 1
            vec_idx(:, nvec) = (/ m1, m2 /)
            vec_xyz(:, nvec) = dble(m1) * u1 + dble(m2) * u2
            vec_len(nvec) = dsqrt(sum(vec_xyz(:, nvec)**2))
        end do
    end do

    best_det = max_det + 1
    best_lsum = 1D30
    do i = 1, nvec
        do j = i + 1, nvec
            dval = vec_idx(1,i)*vec_idx(2,j) - vec_idx(2,i)*vec_idx(1,j)
            if (dval == 0 .or. abs(dval) > max_det) cycle
            angdev = abs(vecang_arr(vec_xyz(:,i), vec_xyz(:,j)) - 90D0)
            if (angdev > ang_tol) cycle
            lsum = vec_len(i) + vec_len(j)
            if (abs(dval) < best_det .or. (abs(dval) == best_det .and. lsum < best_lsum - 1D-8)) then
                c1 = vec_idx(:,i)
                c2 = vec_idx(:,j)
                if (dval < 0) then
                    c2 = -c2
                    dval = -dval
                end if
                !Prefer |a'| <= |b'| while preserving det > 0 via (a', b') -> (b', -a')
                if (vec_len(i) > vec_len(j) + 1D-8) then
                    itmp = c1; c1 = c2; c2 = -itmp
                end if
                Ptry(:,1) = c1
                Ptry(:,2) = c2
                best_det = dval
                best_lsum = lsum
                P2_orth = Ptry
                N_orth = dval
                found_orth = .true.
            end if
        end do
    end do
    end subroutine

    !!--- Detect atomic sublayers & candidate cleavage planes via circular largest-gap unwrapping
    subroutine slab_analyze_sublayers(n_base, w_base, elem_base, d_hkl, z_tol_bohr, &
                                      n_sub, cut_w, cut_gap_A, cut_bot_comp, cut_top_comp, cut_sym, idef_cut)
    integer, intent(in) :: n_base, elem_base(n_base)
    double precision, intent(in) :: w_base(n_base), d_hkl, z_tol_bohr
    integer, intent(out) :: n_sub, idef_cut
    double precision, allocatable, intent(out) :: cut_w(:), cut_gap_A(:)
    character(len=32), allocatable, intent(out) :: cut_bot_comp(:), cut_top_comp(:)
    logical, allocatable, intent(out) :: cut_sym(:)
    integer, allocatable :: ord(:), sub_id(:), cyc_idx(:), elem_tmp(:), sub_ord(:)
    double precision, allocatable :: z_sorted(:), z_unw(:), sub_zlo(:), sub_zhi(:)
    character(len=32), allocatable :: sub_comp(:)
    integer :: i, j, itmp, kmax, idx_cur, m, inext, ib, it, cnt_m, i_pal_best, i_gap_best
    double precision :: d_A, gap_cur, gap_max, z_base, z_val, z_gap, best_pal_gap, best_all_gap
    logical :: is_pal

    d_A = d_hkl * b2a
    allocate(ord(n_base), z_sorted(n_base))
    do i = 1, n_base
        ord(i) = i
        z_sorted(i) = (w_base(i) - floor(w_base(i))) * d_hkl
    end do

    !Sort atoms by z in [0, d_hkl)
    do i = 1, n_base - 1
        do j = i + 1, n_base
            if (z_sorted(ord(j)) < z_sorted(ord(i))) then
                itmp = ord(i); ord(i) = ord(j); ord(j) = itmp
            end if
        end do
    end do

    !Find largest circular gap to avoid ever splitting a sublayer sitting on w=0/1
    gap_max = -1D0
    kmax = n_base
    do i = 1, n_base
        if (i < n_base) then
            gap_cur = z_sorted(ord(i+1)) - z_sorted(ord(i))
        else
            gap_cur = (z_sorted(ord(1)) + d_hkl) - z_sorted(ord(n_base))
        end if
        if (gap_cur > gap_max) then
            gap_max = gap_cur
            kmax = i
        end if
    end do

    allocate(cyc_idx(n_base), z_unw(n_base), sub_id(n_base))
    do i = 1, n_base
        idx_cur = mod(kmax + i - 1, n_base) + 1
        cyc_idx(i) = ord(idx_cur)
        z_val = z_sorted(cyc_idx(i))
        if (i == 1) then
            z_base = z_val
            z_unw(1) = z_val
        else
            if (z_val < z_unw(i-1) - 1D-10) z_val = z_val + d_hkl
            z_unw(i) = z_val
        end if
    end do

    !Cluster unwrapped atoms into atomic sublayers
    n_sub = 1
    sub_id(1) = 1
    if (gap_max > z_tol_bohr) then
        do i = 2, n_base
            if (z_unw(i) - z_unw(i-1) > z_tol_bohr) n_sub = n_sub + 1
            sub_id(i) = n_sub
        end do
    else
        sub_id(1:n_base) = 1
    end if

    allocate(sub_zlo(n_sub), sub_zhi(n_sub), sub_comp(n_sub), elem_tmp(n_base))
    do m = 1, n_sub
        sub_zlo(m) = 1D30
        sub_zhi(m) = -1D30
        cnt_m = 0
        do i = 1, n_base
            if (sub_id(i) == m) then
                if (z_unw(i) < sub_zlo(m)) sub_zlo(m) = z_unw(i)
                if (z_unw(i) > sub_zhi(m)) sub_zhi(m) = z_unw(i)
                cnt_m = cnt_m + 1
                elem_tmp(cnt_m) = elem_base(cyc_idx(i))
            end if
        end do
        call slab_format_formula(cnt_m, elem_tmp(1:cnt_m), sub_comp(m))
    end do

    allocate(cut_w(n_sub), cut_gap_A(n_sub), cut_bot_comp(n_sub), cut_top_comp(n_sub), cut_sym(n_sub), sub_ord(n_sub))
    do m = 1, n_sub
        inext = mod(m, n_sub) + 1
        if (m < n_sub) then
            z_gap = sub_zlo(inext) - sub_zhi(m)
        else
            z_gap = (sub_zlo(1) + d_hkl) - sub_zhi(n_sub)
        end if
        cut_gap_A(m) = max(0D0, z_gap * b2a)
        cut_w(m) = (sub_zhi(m) + 0.5D0 * z_gap) / d_hkl
        cut_w(m) = cut_w(m) - floor(cut_w(m))
        if (abs(cut_w(m)) < 1D-10 .or. abs(cut_w(m) - 1D0) < 1D-10) cut_w(m) = 0D0
        cut_bot_comp(m) = sub_comp(inext)
        cut_top_comp(m) = sub_comp(m)

        !Check full bottom-to-top sublayer compositional palindrome for this cut
        is_pal = .true.
        do j = 1, (n_sub + 1) / 2
            ib = mod(m + j - 1, n_sub) + 1
            it = mod(m + (n_sub - j), n_sub) + 1
            if (trim(sub_comp(ib)) /= trim(sub_comp(it))) then
                is_pal = .false.
                exit
            end if
        end do
        cut_sym(m) = is_pal
        sub_ord(m) = m
    end do

    !Sort candidate cleavage planes by ascending cut_w in [0, 1) for neat display
    do i = 1, n_sub - 1
        do j = i + 1, n_sub
            if (cut_w(j) < cut_w(i) - 1D-10) then
                block
                    double precision :: rtmp
                    character(len=32) :: ctmp
                    logical :: ltmp
                    rtmp = cut_w(i); cut_w(i) = cut_w(j); cut_w(j) = rtmp
                    rtmp = cut_gap_A(i); cut_gap_A(i) = cut_gap_A(j); cut_gap_A(j) = rtmp
                    ctmp = cut_bot_comp(i); cut_bot_comp(i) = cut_bot_comp(j); cut_bot_comp(j) = ctmp
                    ctmp = cut_top_comp(i); cut_top_comp(i) = cut_top_comp(j); cut_top_comp(j) = ctmp
                    ltmp = cut_sym(i); cut_sym(i) = cut_sym(j); cut_sym(j) = ltmp
                end block
            end if
        end do
    end do

    !Choose smart physical default cleavage plane:
    !1) Clear vdW/interlayer gap (>= 2.2 A): pick largest gap (preferring symmetric if tied within 0.05 A)
    !2) Otherwise prefer largest-gap symmetric (non-polar) cut if one exists (e.g. rutile TiO2(110), Si(111))
    !3) Otherwise pick largest-gap cut (e.g. ZnO(0001) long bond)
    best_all_gap = -1D0; i_gap_best = 1
    best_pal_gap = -1D0; i_pal_best = 0
    do m = 1, n_sub
        if (cut_gap_A(m) > best_all_gap + 1D-8) then
            best_all_gap = cut_gap_A(m)
            i_gap_best = m
        end if
        if (cut_sym(m) .and. cut_gap_A(m) > best_pal_gap + 1D-8) then
            best_pal_gap = cut_gap_A(m)
            i_pal_best = m
        end if
    end do

    if (best_all_gap >= 2.2D0) then
        if (i_pal_best > 0 .and. best_all_gap - best_pal_gap <= 0.05D0) then
            idef_cut = i_pal_best
        else
            idef_cut = i_gap_best
        end if
    else if (i_pal_best > 0) then
        idef_cut = i_pal_best
    else
        idef_cut = i_gap_best
    end if

    deallocate(ord, z_sorted, cyc_idx, z_unw, sub_id, sub_zlo, sub_zhi, sub_comp, elem_tmp, sub_ord)
    end subroutine

    !!--- Classify atoms in one repeat unit relative to a specific cut w_cut (works for detected or custom shift)
    subroutine slab_classify_for_cut(n_base, w_base, elem_base, d_hkl, w_cut, z_tol_bohr, &
                                     s_wrap, w_sh, m_sub_of_atom, n_sub_cut, sub_comp_cut, sub_zlo_cut, sub_zhi_cut)
    integer, intent(in) :: n_base, elem_base(n_base)
    double precision, intent(in) :: w_base(n_base), d_hkl, w_cut, z_tol_bohr
    integer, intent(out) :: s_wrap(n_base), m_sub_of_atom(n_base), n_sub_cut
    double precision, intent(out) :: w_sh(n_base)
    character(len=32), allocatable, intent(out) :: sub_comp_cut(:)
    double precision, allocatable, intent(out) :: sub_zlo_cut(:), sub_zhi_cut(:)
    integer, allocatable :: ord(:), elem_tmp(:)
    integer :: i, j, itmp, m, cnt_m
    double precision :: wdiff

    allocate(ord(n_base), elem_tmp(n_base))
    do i = 1, n_base
        wdiff = w_base(i) - w_cut
        !Tiny positive nudge ensures atoms sitting directly on a custom w_cut stay together at bottom (w_sh=0)
        s_wrap(i) = floor(wdiff + 1D-7)
        w_sh(i) = wdiff - dble(s_wrap(i))
        if (w_sh(i) < 0D0) w_sh(i) = 0D0
        ord(i) = i
    end do

    do i = 1, n_base - 1
        do j = i + 1, n_base
            if (w_sh(ord(j)) < w_sh(ord(i))) then
                itmp = ord(i); ord(i) = ord(j); ord(j) = itmp
            end if
        end do
    end do

    n_sub_cut = 1
    m_sub_of_atom(ord(1)) = 1
    do i = 2, n_base
        if ((w_sh(ord(i)) - w_sh(ord(i-1))) * d_hkl > z_tol_bohr) n_sub_cut = n_sub_cut + 1
        m_sub_of_atom(ord(i)) = n_sub_cut
    end do

    allocate(sub_comp_cut(n_sub_cut), sub_zlo_cut(n_sub_cut), sub_zhi_cut(n_sub_cut))
    do m = 1, n_sub_cut
        sub_zlo_cut(m) = 1D30
        sub_zhi_cut(m) = -1D30
        cnt_m = 0
        do i = 1, n_base
            if (m_sub_of_atom(i) == m) then
                if (w_sh(i) * d_hkl < sub_zlo_cut(m)) sub_zlo_cut(m) = w_sh(i) * d_hkl
                if (w_sh(i) * d_hkl > sub_zhi_cut(m)) sub_zhi_cut(m) = w_sh(i) * d_hkl
                cnt_m = cnt_m + 1
                elem_tmp(cnt_m) = elem_base(i)
            end if
        end do
        call slab_format_formula(cnt_m, elem_tmp(1:cnt_m), sub_comp_cut(m))
    end do

    deallocate(ord, elem_tmp)
    end subroutine

    !!--- Parse 1 or 2 real numbers separated by space or comma (if 1 value given, applies to both)
    subroutine slab_parse_1or2_real(str_in, v1, v2, nread, ierr)
    character(len=*), intent(in) :: str_in
    double precision, intent(out) :: v1, v2
    integer, intent(out) :: nread, ierr
    character(len=200) :: buf, tok
    double precision :: vals(2)
    integer :: Llen, pos, tokstart, tokend, ic, ios

    v1 = 0D0; v2 = 0D0; nread = 0; ierr = 0
    buf = adjustl(str_in)
    Llen = len_trim(buf)
    if (Llen == 0) then
        ierr = 1
        return
    end if
    do ic = 1, Llen
        if (buf(ic:ic) == ',' .or. buf(ic:ic) == char(9)) buf(ic:ic) = ' '
    end do
    pos = 1
    do while (pos <= Llen)
        do while (pos <= Llen .and. buf(pos:pos) == ' ')
            pos = pos + 1
        end do
        if (pos > Llen) exit
        tokstart = pos
        do while (pos <= Llen .and. buf(pos:pos) /= ' ')
            pos = pos + 1
        end do
        tokend = pos - 1
        nread = nread + 1
        if (nread > 2) then
            ierr = 1
            return
        end if
        tok = buf(tokstart:tokend)
        read(tok(1:len_trim(tok)), *, iostat=ios) vals(nread)
        if (ios /= 0) then
            ierr = 1
            return
        end if
    end do
    if (nread == 1) then
        v1 = vals(1); v2 = vals(1)
    else if (nread == 2) then
        v1 = vals(1); v2 = vals(2)
    else
        ierr = 1
    end if
    end subroutine

    !!--- Main interactive driver for Option 32: Cleave surface slab with specified Miller index
    subroutine mode_cleave_slab(itrans)
    integer, intent(out) :: itrans
    double precision, parameter :: prim_symprec_A = 0.01D0
    double precision :: H_orig(3,3), H_prim(3,3), H_base(3,3), H_base_inv(3,3)
    double precision :: H_orient(3,3), H_orient_inv(3,3), H_slab_2d(3,3), H_aligned(3,3), Rmat(3,3)
    double precision :: H_final(3,3), P_tot(3,3), Mrow(3,3), A2(2,2), A2_inv(2,2), detA2
    double precision :: d_hkl, n_hat(3), z_tol_A, vac_A, zbot_A, min_thick_A, w_cut
    double precision :: area_A2, surf_a, surf_b, surf_gam, slab_thick_A, actual_vac_A
    double precision :: u1_unit(3), u2_unit(3), unit_a, unit_b, target_La, target_Lb, vtmp1, vtmp2
    double precision :: zmin_s, zmax_s, zshift, Lc_bohr, a_len, b_len, c_len, alp, bet, gam
    double precision :: r_raw(3), r_al(3), uv(2), xy_wrap(2), dmin2, dr(3), dmin_A
    double precision, allocatable :: f_prim(:,:), f_base(:,:), f_orient(:,:), w_base(:), w_sh(:)
    double precision, allocatable :: cut_w(:), cut_gap_A(:), sub_zlo_cut(:), sub_zhi_cut(:)
    double precision, allocatable :: xyz_new(:,:)
    integer(kind=8) :: Q_prim(3,3), hp_raw(3)
    integer :: P_hkl(3,3), P2_orth(2,2), P2_use(2,2), P_inplane(3,3), Hnf_2d(3,3)
    integer :: iok, ierr, ios, h_in, k_in, l_in, g_in, h_use, k_use, l_use, gp
    integer :: ntrans_prim, n_prim, n_base, n_sub, idef_cut, icut_sel, n_sub_cut
    integer :: ithick_mode, isurf_mode, n_rep, n_sub_keep, na, nb, nread, izpos_mode, iuse_prim, iuse_ortho
    integer :: N_orth, N_2d, isel, isel2, n_rep_act, n_new, n_keep_unit, ncenter_old
    integer :: iatm, jatm, krep, t1, t2, idx_out, m_top, m_bot, i, j, m, di, dj, dk, dkmax
    integer, allocatable :: src_prim(:), src_base(:), elem_base(:), elem_orig(:)
    integer, allocatable :: s_wrap(:), m_sub_of_atom(:), src_new(:), elem_new(:), zord(:)
    logical :: found_orth, need_recompute_base, need_recompute_cuts, is_stoich, is_sym_slab, is_int_M
    character(len=200) :: line_in, yn_in
    character(len=32), allocatable :: cut_bot_comp(:), cut_top_comp(:), sub_comp_cut(:)
    character(len=64) :: bulk_formula, slab_formula
    logical, allocatable :: cut_sym(:)
    type(atomtype), allocatable :: a_old(:)

    itrans = 0
    if (ifPBC /= 3) then
        write(*,"(a)") " Error: Surface slab cleaving requires a 3D periodic crystal structure!"
        write(*,*) "Press ENTER button to continue"
        read(*,*)
        return
    end if
    call ct_init_and_check(H_orig, iok)
    if (iok == 0) return

    allocate(elem_orig(ncenter))
    elem_orig(:) = a(:)%index
    call slab_format_formula(ncenter, elem_orig, bulk_formula)
    write(*,"('   Atoms:',i6,'   Formula: ',a)") ncenter, trim(bulk_formula)

    !Prompt for initial Miller index (h k l)
    do while (.true.)
        write(*,"(/,a)") " Input Miller index (h, k, l) relative to current cell, e.g. 1,1,1 or 1 0 0"
        write(*,"(a)") " (4-index hexagonal Bravais-Miller h,k,i,l with h+k+i=0 is also supported; ""q"" to cancel):"
        read(*,"(a)") line_in
        call slab_parse_miller(line_in, h_in, k_in, l_in, ierr)
        if (ierr == -1) then
            deallocate(elem_orig)
            write(*,*) "Cancelled."
            return
        else if (ierr == 0) then
            exit
        else if (ierr == 2) then
            write(*,*) "Error: Miller index (0, 0, 0) is invalid!"
        else if (ierr == 3) then
            write(*,*) "Error: For 4-index Bravais-Miller (h, k, i, l), h + k + i must equal 0!"
        else
            write(*,*) "Error: Invalid Miller index format, please input 3 (or 4) integers!"
        end if
    end do

    g_in = ct_gcd3(h_in, k_in, l_in)
    if (g_in > 1) then
        h_in = h_in / g_in; k_in = k_in / g_in; l_in = l_in / g_in
        write(*,"(' Note: Reduced Miller index to coprime integers: (',i0,', ',i0,', ',i0,')')") h_in, k_in, l_in
    end if

    !Detect primitive cell once (non-destructively)
    call slab_detect_primcell(H_orig, prim_symprec_A, ntrans_prim, Q_prim, H_prim, f_prim, src_prim, n_prim)

    !Initialize default slab settings
    iuse_prim = 1
    if (ntrans_prim <= 1) iuse_prim = 0
    iuse_ortho = 0
    isurf_mode = 1   !1=repetitions (na x nb), 2=approximate target lengths (A)
    na = 1
    nb = 1
    target_La = 10.0D0
    target_Lb = 10.0D0
    vac_A = 15.0D0
    izpos_mode = 1   !1=Centered in c, 2=Bottom atom at zbot_A
    zbot_A = 2.0D0
    z_tol_A = 0.05D0
    ithick_mode = 1  !1=repeat units, 2=atomic sublayers, 3=min thickness (A)
    min_thick_A = 8.0D0
    n_rep = 4
    n_sub_keep = 4
    icut_sel = 0     !0=auto default, >0=detected cut index, -1=manual w_cut
    w_cut = 0D0

    need_recompute_base = .true.
    need_recompute_cuts = .true.

    do while (.true.)
        if (need_recompute_base) then
            if (allocated(f_base)) deallocate(f_base, src_base, elem_base, f_orient, w_base)
            if (iuse_prim == 1 .and. ntrans_prim > 1) then
                H_base = H_prim
                n_base = n_prim
                allocate(f_base(3, n_base), src_base(n_base), elem_base(n_base))
                f_base = f_prim
                src_base = src_prim
                hp_raw = matmul(transpose(Q_prim), int((/ h_in, k_in, l_in /), 8))
                gp = ct_gcd3(int(hp_raw(1)), int(hp_raw(2)), int(hp_raw(3)))
                h_use = int(hp_raw(1)) / gp
                k_use = int(hp_raw(2)) / gp
                l_use = int(hp_raw(3)) / gp
            else
                H_base = H_orig
                n_base = ncenter
                allocate(f_base(3, n_base), src_base(n_base), elem_base(n_base))
                H_base_inv = invmat_3x3(H_orig)
                do iatm = 1, n_base
                    f_base(:,iatm) = matmul(H_base_inv, (/ a(iatm)%x, a(iatm)%y, a(iatm)%z /))
                    do i = 1, 3
                        f_base(i,iatm) = f_base(i,iatm) - floor(f_base(i,iatm))
                        if (abs(f_base(i,iatm)) < 1D-10 .or. abs(f_base(i,iatm) - 1D0) < 1D-10) f_base(i,iatm) = 0D0
                    end do
                    src_base(iatm) = iatm
                end do
                h_use = h_in; k_use = k_in; l_use = l_in
            end if
            do iatm = 1, n_base
                elem_base(iatm) = a(src_base(iatm))%index
            end do

            call slab_miller_basis(h_use, k_use, l_use, H_base, P_hkl, H_orient, d_hkl, n_hat)
            call slab_find_ortho_2d(H_orient(:,1), H_orient(:,2), P2_orth, N_orth, found_orth)
            if (iuse_ortho == 1 .and. .not. found_orth) iuse_ortho = 0

            allocate(f_orient(3, n_base), w_base(n_base))
            H_orient_inv = invmat_3x3(H_orient)
            do iatm = 1, n_base
                r_raw = matmul(H_base, f_base(:,iatm))
                f_orient(:,iatm) = matmul(H_orient_inv, r_raw)
                do i = 1, 3
                    f_orient(i,iatm) = f_orient(i,iatm) - floor(f_orient(i,iatm))
                    if (abs(f_orient(i,iatm)) < 1D-10 .or. abs(f_orient(i,iatm) - 1D0) < 1D-10) f_orient(i,iatm) = 0D0
                end do
                w_base(iatm) = f_orient(3,iatm)
            end do

            !Smart initial default repeat count targeting ~8 A slab thickness
            if (ithick_mode == 1 .and. icut_sel == 0) then
                n_rep = max(1, nint(8.0D0 / (d_hkl * b2a)))
            end if

            need_recompute_base = .false.
            need_recompute_cuts = .true.
        end if

        if (need_recompute_cuts) then
            if (allocated(cut_w)) deallocate(cut_w, cut_gap_A, cut_bot_comp, cut_top_comp, cut_sym)
            call slab_analyze_sublayers(n_base, w_base, elem_base, d_hkl, z_tol_A / b2a, &
                                        n_sub, cut_w, cut_gap_A, cut_bot_comp, cut_top_comp, cut_sym, idef_cut)
            if (icut_sel == 0 .or. icut_sel > n_sub) then
                icut_sel = idef_cut
                w_cut = cut_w(icut_sel)
            else if (icut_sel > 0) then
                w_cut = cut_w(icut_sel)
            end if
            need_recompute_cuts = .false.
        end if

        !Classify sublayers for currently active w_cut to compute exact preview metrics
        if (allocated(s_wrap)) deallocate(s_wrap, w_sh, m_sub_of_atom, sub_comp_cut, sub_zlo_cut, sub_zhi_cut)
        allocate(s_wrap(n_base), w_sh(n_base), m_sub_of_atom(n_base))
        call slab_classify_for_cut(n_base, w_base, elem_base, d_hkl, w_cut, z_tol_A / b2a, &
                                   s_wrap, w_sh, m_sub_of_atom, n_sub_cut, sub_comp_cut, sub_zlo_cut, sub_zhi_cut)

        !Determine active repeat count and sublayer count from thickness mode
        if (ithick_mode == 1) then
            n_rep_act = n_rep
            n_sub_keep = n_rep_act * n_sub_cut
        else if (ithick_mode == 2) then
            n_rep_act = (n_sub_keep + n_sub_cut - 1) / n_sub_cut
        else
            !Minimum atom-to-atom slab thickness >= min_thick_A
            n_rep_act = 1
            do while ((dble(n_rep_act - 1)*d_hkl + (sub_zhi_cut(n_sub_cut) - sub_zlo_cut(1)))*b2a < min_thick_A - 1D-6)
                n_rep_act = n_rep_act + 1
                if (n_rep_act > 500) exit
            end do
            n_rep = n_rep_act
            n_sub_keep = n_rep_act * n_sub_cut
        end if

        !Exact preview of slab thickness, top/bottom sublayers, surface cell dimensions, and atom count
        m_bot = 1
        m_top = mod(n_sub_keep - 1, n_sub_cut) + 1
        krep = (n_sub_keep - 1) / n_sub_cut
        slab_thick_A = (dble(krep) * d_hkl + sub_zhi_cut(m_top) - sub_zlo_cut(1)) * b2a

        if (iuse_ortho == 1 .and. found_orth) then
            P2_use = P2_orth
        else
            P2_use = reshape((/ 1, 0, 0, 1 /), (/ 2, 2 /))
        end if
        u1_unit = dble(P2_use(1,1))*H_orient(:,1) + dble(P2_use(2,1))*H_orient(:,2)
        u2_unit = dble(P2_use(1,2))*H_orient(:,1) + dble(P2_use(2,2))*H_orient(:,2)
        unit_a = dsqrt(sum(u1_unit**2)) * b2a
        unit_b = dsqrt(sum(u2_unit**2)) * b2a
        if (isurf_mode == 2) then
            na = max(1, nint(target_La / unit_a))
            nb = max(1, nint(target_Lb / unit_b))
        end if
        if (iuse_ortho == 1 .and. found_orth) then
            N_2d = N_orth * na * nb
        else
            N_2d = na * nb
        end if
        H_slab_2d(:,1) = dble(na) * u1_unit
        H_slab_2d(:,2) = dble(nb) * u2_unit
        H_slab_2d(:,3) = H_orient(:,3)
        surf_a = dsqrt(sum(H_slab_2d(:,1)**2)) * b2a
        surf_b = dsqrt(sum(H_slab_2d(:,2)**2)) * b2a
        surf_gam = vecang_arr(H_slab_2d(:,1), H_slab_2d(:,2))
        call calc_vecarea(H_slab_2d(:,1)*b2a, H_slab_2d(:,2)*b2a, area_A2)

        n_keep_unit = 0
        do iatm = 1, n_base
            if (m_sub_of_atom(iatm) <= m_top) n_keep_unit = n_keep_unit + 1
        end do
        n_new = N_2d * (krep * n_base + n_keep_unit)

        !Display interactive menu
        write(*,*)
        write(*,"(' ================ Cleave surface slab: (',i0,', ',i0,', ',i0,') ================')") h_in, k_in, l_in
        if (iuse_prim == 1 .and. ntrans_prim > 1) then
            write(*,"(' Primitive cell used (vol factor 1/',i0,', prim. Miller: (',i0,', ',i0,', ',i0,'))')") &
                ntrans_prim, h_use, k_use, l_use
        end if
        write(*,"(' Surface cell: a''=',f9.4,' A,  b''=',f9.4,' A,  gamma''=',f8.3,' deg,  Area=',f9.3,' A^2')") &
            surf_a, surf_b, surf_gam, area_A2
        write(*,"(' d_hkl =',f8.4,' A   (',i0,' sublayer(s) & ',i0,' atom(s) per repeat unit)   Est. slab atoms:',i6)") &
            d_hkl*b2a, n_sub_cut, n_base, n_new
        write(*,"(' Preview: thickness =',f8.3,' A,  Bottom: ',a,',  Top: ',a)") &
            slab_thick_A, trim(sub_comp_cut(m_bot)), trim(sub_comp_cut(m_top))
        write(*,*)
        write(*,*) "Detected cleavage planes (terminations within 1 repeat unit):"
        do m = 1, n_sub
            if (cut_sym(m)) then
                write(*,"(2x,i3,') Shift=',f7.4,'  Gap=',f7.3,' A   Bottom: ',a12,'  Top: ',a12,' [Symmetric]')") &
                    m, cut_w(m), cut_gap_A(m), cut_bot_comp(m)(1:12), cut_top_comp(m)(1:12)
            else
                write(*,"(2x,i3,') Shift=',f7.4,'  Gap=',f7.3,' A   Bottom: ',a12,'  Top: ',a12)") &
                    m, cut_w(m), cut_gap_A(m), cut_bot_comp(m)(1:12), cut_top_comp(m)(1:12)
            end if
        end do

        write(*,*)
        write(*,*) "-1 Return without modifying geometry"
        write(*,*) " 0 Build the surface slab now!"
        write(*,"('  1 Set Miller index (h k l)                    Current: (',i0,', ',i0,', ',i0,')')") h_in, k_in, l_in
        if (ithick_mode == 1) then
            write(*,"('  2 Set slab thickness / number of layers       Current:',i4,' repeat unit(s) (',&
                &i0,' sublayers, ',f6.2,' A)')") n_rep_act, n_sub_keep, slab_thick_A
        else if (ithick_mode == 2) then
            write(*,"('  2 Set slab thickness / number of layers       Current:',i4,' atomic sublayer(s) (',&
                &f6.2,' A)')") n_sub_keep, slab_thick_A
        else
            write(*,"('  2 Set slab thickness / number of layers       Current: >=',f6.2,' A (',&
                &i0,' repeat units, ',f6.2,' A)')") min_thick_A, n_rep_act, slab_thick_A
        end if
        if (vac_A > 1D-6) then
            write(*,"('  3 Set vacuum thickness                        Current:',f8.3,' Angstrom')") vac_A
        else
            write(*,"('  3 Set vacuum thickness                        Current:  0.000 Angstrom (oriented bulk cell)')")
        end if
        if (icut_sel > 0) then
            write(*,"('  4 Set cleavage plane (termination / shift)    Current: #',i0,' (shift=',f7.4,')')") icut_sel, w_cut
        else
            write(*,"('  4 Set cleavage plane (termination / shift)    Current: Custom (shift=',f7.4,')')") w_cut
        end if
        if (isurf_mode == 1) then
            write(*,"('  5 Set in-plane supercell / surface size       Current: ',i0,' x ',i0,' (',&
                &f6.2,' x ',f6.2,' A)')") na, nb, surf_a, surf_b
        else
            write(*,"('  5 Set in-plane supercell / surface size       Current: ~',f5.1,' x ',f5.1,' A -> ',&
                &i0,' x ',i0,' (',f6.2,' x ',f6.2,' A)')") target_La, target_Lb, na, nb, surf_a, surf_b
        end if
        if (izpos_mode == 1) then
            write(*,"('  6 Set slab Z positioning                      Current: Centered in c')")
        else
            write(*,"('  6 Set slab Z positioning                      Current: Bottom atom at Z =',f7.3,' A')") zbot_A
        end if
        if (ntrans_prim > 1) then
            if (iuse_prim == 1) then
                write(*,"('  7 Use minimal surface periodicity             Current: Yes (1/',&
                    &i0,' bulk vol, minimal surface cell)')") ntrans_prim
            else
                write(*,"('  7 Use minimal surface periodicity             Current: No (use loaded conventional cell)')")
            end if
        else
            write(*,"('  7 Use minimal surface periodicity             Current: N/A (input cell is already primitive)')")
        end if
        if (iuse_ortho == 1) then
            write(*,"('  8 Toggle orthogonalizing surface cell (a''b'')  Current: Yes (exact 90 deg, area x',i0,')')") N_orth
        else if (found_orth .and. N_orth > 1) then
            write(*,"('  8 Toggle orthogonalizing surface cell (a''b'')  Current: No (exact 90 deg exists, area x',i0,')')") N_orth
        else if (found_orth .and. N_orth == 1) then
            write(*,"('  8 Toggle orthogonalizing surface cell (a''b'')  Current: Already orthogonal (90 deg)')")
        else
            write(*,"('  8 Toggle orthogonalizing surface cell (a''b'')  Current: No (no small exact 90 deg cell)')")
        end if
        write(*,"('  9 Set layer grouping tolerance                Current:',f7.4,' Angstrom')") z_tol_A

        read(*,*,iostat=ios) isel
        if (ios /= 0) then
            write(*,*) "Error: Please input a valid integer option!"
            cycle
        end if

        if (isel == -1) then
            write(*,*) "Cancelled."
            exit
        else if (isel == 1) then
            write(*,*) "Input new Miller index (h, k, l) or 4-index (h, k, i, l) (""q"" to keep current):"
            read(*,"(a)") line_in
            call slab_parse_miller(line_in, isel2, m, i, ierr)
            if (ierr == 0) then
                g_in = ct_gcd3(isel2, m, i)
                h_in = isel2 / g_in; k_in = m / g_in; l_in = i / g_in
                if (g_in > 1) write(*,"(' Note: Reduced to coprime integers: (',i0,', ',i0,', ',i0,')')") h_in, k_in, l_in
                icut_sel = 0
                need_recompute_base = .true.
            else if (ierr /= -1) then
                write(*,*) "Error: Invalid Miller index!"
            end if
        else if (isel == 2) then
            write(*,*) "How to specify slab thickness?"
            write(*,*) "1 Number of repeat units (multiples of d_hkl, guarantees bulk stoichiometry)"
            write(*,*) "2 Number of atomic sublayers (allows odd/symmetric terminations or single monolayers)"
            write(*,*) "3 Minimum slab thickness in Angstrom (atom-to-atom thickness)"
            read(*,*,iostat=ios) isel2
            if (ios /= 0) cycle
            if (isel2 == 1) then
                write(*,"(' Input number of repeat units (integer >= 1, current=',i0,'):')") n_rep_act
                read(*,*,iostat=ios) m
                if (ios == 0 .and. m >= 1) then
                    ithick_mode = 1
                    n_rep = m
                else
                    write(*,*) "Error: Must be an integer >= 1!"
                end if
            else if (isel2 == 2) then
                write(*,"(' Input number of atomic sublayers (integer >= 1, 1 repeat =',i0,' sublayers):')") n_sub_cut
                read(*,*,iostat=ios) m
                if (ios == 0 .and. m >= 1) then
                    ithick_mode = 2
                    n_sub_keep = m
                else
                    write(*,*) "Error: Must be an integer >= 1!"
                end if
            else if (isel2 == 3) then
                write(*,*) "Input minimum slab thickness in Angstrom (e.g. 10.0):"
                read(*,*,iostat=ios) min_thick_A
                if (ios == 0 .and. min_thick_A >= 0D0) then
                    ithick_mode = 3
                else
                    write(*,*) "Error: Must be a non-negative real number!"
                end if
            end if
        else if (isel == 3) then
            write(*,*) "Input vacuum thickness in Angstrom (e.g. 15.0; input 0 for oriented bulk cell without vacuum):"
            read(*,*,iostat=ios) actual_vac_A
            if (ios == 0 .and. actual_vac_A >= 0D0) then
                vac_A = actual_vac_A
            else
                write(*,*) "Error: Vacuum thickness must be >= 0!"
            end if
        else if (isel == 4) then
            write(*,"(' Input index of detected cleavage plane (1 to ',i0,'), or -1 to enter custom fractional shift:')") n_sub
            read(*,*,iostat=ios) isel2
            if (ios /= 0) cycle
            if (isel2 >= 1 .and. isel2 <= n_sub) then
                icut_sel = isel2
                w_cut = cut_w(icut_sel)
            else if (isel2 == -1) then
                write(*,*) "Input custom fractional shift w_cut along surface normal in [0, 1), e.g. 0.25:"
                read(*,*,iostat=ios) w_cut
                if (ios == 0) then
                    w_cut = w_cut - floor(w_cut)
                    icut_sel = -1
                end if
            else
                write(*,*) "Error: Index out of range!"
            end if
        else if (isel == 5) then
            write(*,"(' Current single surface unit cell: a0 =',f8.4,' A,  b0 =',f8.4,' A')") unit_a, unit_b
            write(*,*) "How to specify in-plane surface size?"
            write(*,*) "1 Specify number of repetitions (na, nb)"
            write(*,*) "2 Specify approximate expected surface lengths along a' and b' (in Angstrom)"
            read(*,*,iostat=ios) isel2
            if (ios /= 0) cycle
            if (isel2 == 1) then
                write(*,*) "Input repetitions na, nb (or a single integer n for n x n), e.g. 2,2 or 3 2 or 3:"
                read(*,"(a)") line_in
                call slab_parse_1or2_real(line_in, vtmp1, vtmp2, nread, ierr)
                if (ierr == 0 .and. vtmp1 >= 0.5D0 .and. vtmp2 >= 0.5D0 .and. &
                    abs(vtmp1 - dble(nint(vtmp1))) < 1D-6 .and. abs(vtmp2 - dble(nint(vtmp2))) < 1D-6) then
                    isurf_mode = 1
                    na = nint(vtmp1)
                    nb = nint(vtmp2)
                else
                    write(*,*) "Error: Please input 1 or 2 positive integers!"
                end if
            else if (isel2 == 2) then
                write(*,"(a)") " Input approximate expected lengths along a' and b' in Angstrom"
                write(*,"(a)") " (e.g. 12,15 for ~12 x 15 A, or a single value 12 for ~12 x 12 A):"
                read(*,"(a)") line_in
                call slab_parse_1or2_real(line_in, vtmp1, vtmp2, nread, ierr)
                if (ierr == 0 .and. vtmp1 > 0D0 .and. vtmp2 > 0D0) then
                    isurf_mode = 2
                    target_La = vtmp1
                    target_Lb = vtmp2
                    na = max(1, nint(target_La / unit_a))
                    nb = max(1, nint(target_Lb / unit_b))
                    write(*,"(' Automatically set repetitions to ',i0,' x ',i0,' -> surface size: ',&
                        &f7.3,' x ',f7.3,' A')") na, nb, dble(na)*unit_a, dble(nb)*unit_b
                else
                    write(*,*) "Error: Please input 1 or 2 positive real numbers!"
                end if
            end if
        else if (isel == 6) then
            write(*,*) "Choose slab positioning along Z (c-axis):"
            write(*,*) "1 Centered in the cell (equal vacuum on bottom and top)"
            write(*,*) "2 Place bottom atom at a specified Z coordinate (in Angstrom)"
            read(*,*,iostat=ios) isel2
            if (ios /= 0) cycle
            if (isel2 == 1) then
                izpos_mode = 1
            else if (isel2 == 2) then
                write(*,*) "Input Z coordinate of bottom atom in Angstrom, e.g. 2.0 (must be >= 0):"
                read(*,*,iostat=ios) zbot_A
                if (ios == 0 .and. zbot_A >= 0D0) then
                    izpos_mode = 2
                else
                    write(*,*) "Error: Z coordinate must be >= 0!"
                end if
            end if
        else if (isel == 7) then
            if (ntrans_prim > 1) then
                iuse_prim = 1 - iuse_prim
                icut_sel = 0
                need_recompute_base = .true.
            else
                write(*,*) "Note: The input cell is already a primitive cell."
            end if
        else if (isel == 8) then
            if (iuse_ortho == 1) then
                iuse_ortho = 0
            else if (found_orth) then
                if (N_orth == 1) then
                    write(*,*) "Note: The surface cell is already orthogonal (gamma = 90 deg)."
                else
                    iuse_ortho = 1
                end if
            else
                write(*,"(a)") " Note: No exact orthogonal 2D surface cell (|gamma-90| <= 0.05 deg) was found within area x12."
                write(*,"(a)") "       You can build this slab first and then use Option 29 for a quasi-orthogonal cell."
            end if
        else if (isel == 9) then
            write(*,*) "Input sublayer clustering tolerance along surface normal in Angstrom (e.g. 0.05):"
            read(*,*,iostat=ios) actual_vac_A
            if (ios == 0 .and. actual_vac_A > 0D0) then
                z_tol_A = actual_vac_A
                icut_sel = 0
                need_recompute_cuts = .true.
            else
                write(*,*) "Error: Tolerance must be > 0!"
            end if
        else if (isel == 0) then
            !Validate zero-vacuum case
            if (vac_A <= 1D-6 .and. mod(n_sub_keep, n_sub_cut) /= 0) then
                write(*,"(/,a)") " Error: Zero vacuum (oriented 3D bulk cell) requires a complete integer number of repeat units!"
                write(*,"(a)") "        Either increase vacuum thickness (Option 3) or set thickness by repeat units (Option 2)."
                cycle
            end if
            if (vac_A > 1D-6 .and. izpos_mode == 2 .and. zbot_A > vac_A) then
                write(*,"(/,a,f7.3,a)") " Warning: Bottom Z (", zbot_A, " A) exceeds vacuum thickness; clamping to vacuum/2."
                zbot_A = 0.5D0 * vac_A
            end if

            !Build exact in-plane integer matrix P_inplane and HNF cosets
            P_inplane = 0
            P_inplane(1:2, 1) = P2_use(:,1) * na
            P_inplane(1:2, 2) = P2_use(:,2) * nb
            P_inplane(3, 3) = 1
            call ct_hnf_3xn(3, P_inplane, Hnf_2d)

            !Rigid alignment Rmat (det=+1): A1 -> +X, A1xA2 -> +Z (= outward normal +n_hat)
            call ct_align_rotmat(H_slab_2d, Rmat, H_aligned)
            A2(1:2, 1) = H_aligned(1:2, 1)
            A2(1:2, 2) = H_aligned(1:2, 2)
            detA2 = A2(1,1)*A2(2,2) - A2(1,2)*A2(2,1)
            A2_inv(1,1) =  A2(2,2) / detA2
            A2_inv(1,2) = -A2(1,2) / detA2
            A2_inv(2,1) = -A2(2,1) / detA2
            A2_inv(2,2) =  A2(1,1) / detA2

            allocate(xyz_new(3, n_new), src_new(n_new), elem_new(n_new), zord(n_new))
            idx_out = 0
            do krep = 0, n_rep_act - 1
                do iatm = 1, n_base
                    if (krep * n_sub_cut + m_sub_of_atom(iatm) > n_sub_keep) cycle
                    do t1 = 0, Hnf_2d(1,1) - 1
                        do t2 = 0, Hnf_2d(2,2) - 1
                            r_raw = (f_orient(1,iatm) + dble(t1)) * H_orient(:,1) &
                                  + (f_orient(2,iatm) + dble(t2)) * H_orient(:,2) &
                                  + (f_orient(3,iatm) - dble(s_wrap(iatm)) + dble(krep)) * H_orient(:,3)
                            r_al = matmul(Rmat, r_raw)
                            !Wrap strictly in-plane (u,v) into [0,1)^2 while preserving exact Cartesian Z
                            uv = matmul(A2_inv, r_al(1:2))
                            uv(1) = uv(1) - floor(uv(1))
                            uv(2) = uv(2) - floor(uv(2))
                            if (abs(uv(1)) < 1D-10 .or. abs(uv(1) - 1D0) < 1D-10) uv(1) = 0D0
                            if (abs(uv(2)) < 1D-10 .or. abs(uv(2) - 1D0) < 1D-10) uv(2) = 0D0
                            xy_wrap = matmul(A2, uv)
                            idx_out = idx_out + 1
                            xyz_new(1, idx_out) = xy_wrap(1)
                            xyz_new(2, idx_out) = xy_wrap(2)
                            xyz_new(3, idx_out) = r_al(3)
                            src_new(idx_out) = src_base(iatm)
                            elem_new(idx_out) = elem_base(iatm)
                        end do
                    end do
                end do
            end do
            n_new = idx_out

            !Set final c-vector and Z positioning
            zmin_s = minval(xyz_new(3, 1:n_new))
            zmax_s = maxval(xyz_new(3, 1:n_new))
            H_final(:,1) = H_aligned(:,1)
            H_final(:,2) = H_aligned(:,2)
            if (vac_A > 1D-6) then
                Lc_bohr = (zmax_s - zmin_s) + vac_A / b2a
                if (izpos_mode == 1) then
                    zshift = 0.5D0 * (vac_A / b2a) - zmin_s
                else
                    zshift = (zbot_A / b2a) - zmin_s
                end if
                xyz_new(3, 1:n_new) = xyz_new(3, 1:n_new) + zshift
                H_final(:,3) = (/ 0D0, 0D0, Lc_bohr /)
            else
                !Zero vacuum: keep exact 3D bulk repeat vector c' = n_rep_act * v3_aligned and wrap in 3D
                H_final(:,3) = dble(n_rep_act) * H_aligned(:,3)
                block
                    double precision :: H_fin_inv(3,3), f3d(3)
                    H_fin_inv = invmat_3x3(H_final)
                    do i = 1, n_new
                        f3d = matmul(H_fin_inv, xyz_new(:,i))
                        do j = 1, 3
                            f3d(j) = f3d(j) - floor(f3d(j))
                            if (abs(f3d(j)) < 1D-10 .or. abs(f3d(j) - 1D0) < 1D-10) f3d(j) = 0D0
                        end do
                        xyz_new(:,i) = matmul(H_final, f3d)
                    end do
                end block
            end if

            !Sort slab atoms from bottom to top (ascending Z, tie-break by Y then X)
            do i = 1, n_new
                zord(i) = i
            end do
            do i = 1, n_new - 1
                do j = i + 1, n_new
                    if (xyz_new(3, zord(j)) < xyz_new(3, zord(i)) - 1D-6 .or. &
                       (abs(xyz_new(3, zord(j)) - xyz_new(3, zord(i))) <= 1D-6 .and. &
                        xyz_new(2, zord(j)) < xyz_new(2, zord(i)) - 1D-6) .or. &
                       (abs(xyz_new(3, zord(j)) - xyz_new(3, zord(i))) <= 1D-6 .and. &
                        abs(xyz_new(2, zord(j)) - xyz_new(2, zord(i))) <= 1D-6 .and. &
                        xyz_new(1, zord(j)) < xyz_new(1, zord(i)) - 1D-6)) then
                        m = zord(i); zord(i) = zord(j); zord(j) = m
                    end if
                end do
            end do

            !Compute total transformation matrix M relative to original input cell
            if (iuse_prim == 1 .and. ntrans_prim > 1) then
                P_tot = matmul(matmul(dble(Q_prim) / dble(ntrans_prim), dble(P_hkl)), dble(P_inplane))
            else
                P_tot = matmul(dble(P_hkl), dble(P_inplane))
            end if
            Mrow = transpose(P_tot)
            is_int_M = (maxval(abs(Mrow - dble(nint(Mrow)))) < 1D-8)

            !Check stoichiometry, top/bottom symmetry, and minimum nearest-neighbor distance
            call slab_format_formula(n_new, elem_new(1:n_new), slab_formula)
            is_stoich = slab_is_stoichiometric(size(elem_orig), elem_orig, n_new, elem_new(1:n_new))
            is_sym_slab = (trim(sub_comp_cut(m_bot)) == trim(sub_comp_cut(m_top)))
            if (is_sym_slab) then
                do j = 1, (n_sub_keep + 1) / 2
                    i = mod(j - 1, n_sub_cut) + 1
                    m = mod(n_sub_keep - j, n_sub_cut) + 1
                    if (trim(sub_comp_cut(i)) /= trim(sub_comp_cut(m))) then
                        is_sym_slab = .false.
                        exit
                    end if
                end do
            end if

            dmin_A = -1D0
            if (n_new >= 2 .and. n_new <= 3000) then
                dmin2 = 1D30
                dkmax = 0
                if (vac_A <= 1D-6) dkmax = 1
                do i = 1, n_new
                    do j = i, n_new
                        do di = -1, 1
                            do dj = -1, 1
                                do dk = -dkmax, dkmax
                                    if (i == j .and. di == 0 .and. dj == 0 .and. dk == 0) cycle
                                    dr = xyz_new(:,j) - xyz_new(:,i) + dble(di)*H_final(:,1) &
                                       + dble(dj)*H_final(:,2) + dble(dk)*H_final(:,3)
                                    if (sum(dr**2) < dmin2) dmin2 = sum(dr**2)
                                end do
                            end do
                        end do
                    end do
                end do
                if (dmin2 < 1D29) dmin_A = dsqrt(dmin2) * b2a
            end if

            !Commit new slab structure to Multiwfn globals
            ncenter_old = ncenter
            allocate(a_old(ncenter_old))
            a_old = a
            deallocate(a)
            ncenter = n_new
            allocate(a(ncenter))
            do i = 1, ncenter
                j = zord(i)
                a(i) = a_old(src_new(j))
                a(i)%x = xyz_new(1, j)
                a(i)%y = xyz_new(2, j)
                a(i)%z = xyz_new(3, j)
            end do
            deallocate(a_old, xyz_new, src_new, elem_new, zord)

            call ct_update_pbc_globals(H_final, 1D0)
            call guessnelec

            !Print comprehensive slab summary
            write(*,*)
            write(*,*) "Surface slab cleaving completed!"
            write(*,"(' Miller index: (',i0,', ',i0,', ',i0,')   (Number of atoms:',i7,' ->',i7,')')") &
                h_in, k_in, l_in, ncenter_old, ncenter
            if (iuse_prim == 1 .and. ntrans_prim > 1) then
                write(*,"(' Reduced primitive cell used (1/',i0,' bulk vol; prim. Miller: (',i0,', ',i0,', ',i0,'))')") &
                    ntrans_prim, h_use, k_use, l_use
            end if
            write(*,"(a)") " Orientation matrix M relative to original bulk cell (a', b' = surface vectors; c_bulk' = 1 repeat):"
            if (is_int_M) then
                write(*,"('   a''      =',i4,'*a',sp,i4,'*b',i4,'*c',ss)") nint(Mrow(1,1)), nint(Mrow(1,2)), nint(Mrow(1,3))
                write(*,"('   b''      =',i4,'*a',sp,i4,'*b',i4,'*c',ss)") nint(Mrow(2,1)), nint(Mrow(2,2)), nint(Mrow(2,3))
                write(*,"('   c_bulk'' =',i4,'*a',sp,i4,'*b',i4,'*c',ss)") nint(Mrow(3,1)), nint(Mrow(3,2)), nint(Mrow(3,3))
            else
                write(*,"('   a''      =',f9.5,'*a',sp,f9.5,'*b',f9.5,'*c',ss)") Mrow(1,1), Mrow(1,2), Mrow(1,3)
                write(*,"('   b''      =',f9.5,'*a',sp,f9.5,'*b',f9.5,'*c',ss)") Mrow(2,1), Mrow(2,2), Mrow(2,3)
                write(*,"('   c_bulk'' =',f9.5,'*a',sp,f9.5,'*b',f9.5,'*c',ss)") Mrow(3,1), Mrow(3,2), Mrow(3,3)
            end if
            write(*,"(' Interplanar spacing d_hkl:',f10.5,' A    Surface area:',f11.4,' A^2')") d_hkl*b2a, area_A2
            if (vac_A > 1D-6) then
                write(*,"(' Slab thickness (z_max - z_min):',f9.4,' A    Vacuum thickness:',f9.4,' A')") &
                    (zmax_s - zmin_s)*b2a, vac_A
            else
                write(*,"(' Oriented 3D bulk cell (vacuum = 0.000 A), repeat units:',i4)") n_rep_act
            end if
            write(*,"(' Atomic sublayers:',i4,'   Bottom layer: ',a,'   Top layer: ',a)") &
                n_sub_keep, trim(sub_comp_cut(m_bot)), trim(sub_comp_cut(m_top))
            if (is_stoich) then
                write(*,"(' Formula: ',a,'   Stoichiometric: Yes (bulk: ',a,')')") trim(slab_formula), trim(bulk_formula)
            else
                write(*,"(' Formula: ',a,'   Stoichiometric: No  (bulk: ',a,')')") trim(slab_formula), trim(bulk_formula)
            end if
            if (is_sym_slab) then
                write(*,"(a)") " Compositional top/bottom symmetry: Yes"
            else
                write(*,"(a)") " Compositional top/bottom symmetry: No"
            end if
            if (dmin_A > 0D0) then
                write(*,"(' Minimum nearest-neighbor atomic distance:',f9.4,' Angstrom')") dmin_A
                if (dmin_A < 0.7D0) write(*,"(a)") " Warning: Very short interatomic distance detected!"
            end if
            write(*,*) "New cell vectors (in Angstrom):"
            write(*,"('   Cell vector 1:',3f11.5,'   Norm:',f11.5)") cellv1*b2a, dsqrt(sum(cellv1**2))*b2a
            write(*,"('   Cell vector 2:',3f11.5,'   Norm:',f11.5)") cellv2*b2a, dsqrt(sum(cellv2**2))*b2a
            write(*,"('   Cell vector 3:',3f11.5,'   Norm:',f11.5)") cellv3*b2a, dsqrt(sum(cellv3**2))*b2a
            call getcellabc(a_len, b_len, c_len, alp, bet, gam)
            write(*,"(' New cell angles:  Alpha=',f9.4,'  Beta=',f9.4,'  Gamma=',f9.4,' degree')") alp, bet, gam
            itrans = 1
            exit
        end if
    end do

    if (allocated(elem_orig)) deallocate(elem_orig)
    if (allocated(f_prim)) deallocate(f_prim, src_prim)
    if (allocated(f_base)) deallocate(f_base, src_base, elem_base, f_orient, w_base)
    if (allocated(cut_w)) deallocate(cut_w, cut_gap_A, cut_bot_comp, cut_top_comp, cut_sym)
    if (allocated(s_wrap)) deallocate(s_wrap, w_sh, m_sub_of_atom, sub_comp_cut, sub_zlo_cut, sub_zhi_cut)
    end subroutine

    !=======================================================================
    ! Mode 5 (Option 33): Build heterostructure from two periodic structures
    !=======================================================================

    !!--- Safely load a second periodic crystal file without clobbering Part A's active globals
    !ierr=0: success, =1: file not found, =2: failed to load atoms, =3: not a 2D/3D periodic structure
    subroutine ht_load_second_file(fpath_in, a_out, n_out, ifpbc_out, cv1_out, cv2_out, cv3_out, ierr)
    character(len=*), intent(in) :: fpath_in
    type(atomtype), allocatable, intent(out) :: a_out(:)
    integer, intent(out) :: n_out, ifpbc_out, ierr
    double precision, intent(out) :: cv1_out(3), cv2_out(3), cv3_out(3)
    type(atomtype), allocatable :: a_save(:)
    integer :: n_save, ifpbc_save, ires_save, iftype_save, Llen, i
    double precision :: cv1_save(3), cv2_save(3), cv3_save(3), nelec_save, na_save, nb_save
    character(len=200) :: fpath, fname_save
    logical :: fexist

    ierr = 0
    n_out = 0
    ifpbc_out = 0
    cv1_out = 0D0; cv2_out = 0D0; cv3_out = 0D0

    fpath = adjustl(fpath_in)
    Llen = len_trim(fpath)
    if (Llen >= 2) then
        if ((fpath(1:1) == '"' .and. fpath(Llen:Llen) == '"') .or. &
            (fpath(1:1) == "'" .and. fpath(Llen:Llen) == "'")) then
            fpath = adjustl(fpath(2:Llen-1))
            Llen = len_trim(fpath)
        end if
    end if
    if (Llen == 0) then
        ierr = 1
        return
    end if

    inquire(file=trim(fpath), exist=fexist)
    if (.not. fexist) then
        ierr = 1
        return
    end if

    !Backup current Part A globals
    n_save = ncenter
    allocate(a_save(n_save))
    a_save = a
    ifpbc_save = ifPBC
    cv1_save = cellv1; cv2_save = cellv2; cv3_save = cellv3
    nelec_save = nelec; na_save = naelec; nb_save = nbelec
    ires_save = iresinfo
    iftype_save = ifiletype
    fname_save = filename

    !Reset PBC before loading so non-periodic files cannot inherit Part A's cell
    ifPBC = 0
    cellv1 = 0D0; cellv2 = 0D0; cellv3 = 0D0
    ncenter = 0
    if (allocated(a)) deallocate(a)

    call readinfile(trim(fpath), 1)

    if (.not. allocated(a) .or. ncenter < 1) then
        ierr = 2
    else if (ifPBC < 2) then
        ierr = 3
    else
        n_out = ncenter
        allocate(a_out(n_out))
        a_out = a
        ifpbc_out = ifPBC
        cv1_out = cellv1; cv2_out = cellv2; cv3_out = cellv3
    end if

    !Restore Part A globals unconditionally
    if (allocated(a)) deallocate(a)
    ncenter = n_save
    allocate(a(ncenter))
    a = a_save
    deallocate(a_save)
    ifPBC = ifpbc_save
    cellv1 = cv1_save; cellv2 = cv2_save; cellv3 = cv3_save
    nelec = nelec_save; naelec = na_save; nbelec = nb_save
    iresinfo = ires_save
    ifiletype = iftype_save
    filename = fname_save
    call init_PBC
    if (allocated(connmat)) deallocate(connmat)
    if (allocated(fragatm)) deallocate(fragatm)
    allocate(fragatm(ncenter))
    nfragatm = ncenter
    forall (i = 1:nfragatm) fragatm(i) = i
    end subroutine

    !!--- Extract 2D in-plane lattice L2d, unwrapped 2D fractional coords, and Cartesian heights z_rel
    !Handles non-orthogonal stacking vectors, atoms wrapped across periodic boundaries, and 3D flip (C2x)
    subroutine ht_extract_layer_2d(natm, a_in, ifpbc_in, cv1, cv2, cv3, iaxis_in, iflip, &
                                   L2d, uv_2d, z_rel, thick_bohr, area_bohr2, vac_hint_axis, ierr)
    integer, intent(in) :: natm, ifpbc_in, iaxis_in, iflip
    type(atomtype), intent(in) :: a_in(natm)
    double precision, intent(in) :: cv1(3), cv2(3), cv3(3)
    double precision, intent(out) :: L2d(2,2), thick_bohr, area_bohr2
    double precision, allocatable, intent(out) :: uv_2d(:,:), z_rel(:)
    integer, intent(out) :: vac_hint_axis, ierr
    double precision :: v1(3), v2(3), v3(3), vtmp(3), nhat(3), H3(3,3), H3_inv(3,3)
    double precision :: Rmat(3,3), H_al(3,3), L2_inv(2,2), detL2, r0(3), f3(3), r_unw(3), r_al(3)
    double precision :: f_cut, gap_max, gap_cur, zmin_v, zmax_v, hperp, gap_ax(3), h_ax(3)
    double precision, allocatable :: f_dir(:), f_ord(:)
    integer :: iaxis, i, j, k, kmax, swrap, idir_check
    double precision :: ftmp

    ierr = 0
    vac_hint_axis = 0
    thick_bohr = 0D0
    area_bohr2 = 0D0
    L2d = 0D0

    iaxis = iaxis_in
    if (ifpbc_in == 2) iaxis = 3

    if (iaxis == 3) then
        v1 = cv1; v2 = cv2; v3 = cv3
    else if (iaxis == 1) then
        v1 = cv2; v2 = cv3; v3 = cv1
    else
        v1 = cv3; v2 = cv1; v3 = cv2
    end if

    call vecprodv(v1, v2, nhat)
    area_bohr2 = dsqrt(sum(nhat**2))
    if (area_bohr2 < 1D-10) then
        ierr = 1
        return
    end if
    nhat = nhat / area_bohr2

    if (ifpbc_in == 2) then
        v3 = nhat
    else
        if (dot_product(v3, nhat) < 0D0) then
            vtmp = v1; v1 = v2; v2 = vtmp
            nhat = -nhat
        end if
        if (abs(dot_product(v3, nhat)) < 1D-10) then
            ierr = 1
            return
        end if
    end if

    H3(:,1) = v1; H3(:,2) = v2; H3(:,3) = v3
    H3_inv = invmat_3x3(H3)

    !Check vacuum gaps along all 3 axes to provide a helpful hint if vacuum lies along a/b instead of c
    if (ifpbc_in == 3) then
        block
            double precision :: Hall(3,3), Hall_inv(3,3), ctmp(3), fvals(natm)
            Hall(:,1) = cv1; Hall(:,2) = cv2; Hall(:,3) = cv3
            Hall_inv = invmat_3x3(Hall)
            do idir_check = 1, 3
                if (idir_check == 1) call vecprodv(cv2, cv3, ctmp)
                if (idir_check == 2) call vecprodv(cv3, cv1, ctmp)
                if (idir_check == 3) call vecprodv(cv1, cv2, ctmp)
                if (dsqrt(sum(ctmp**2)) > 1D-10) then
                    h_ax(idir_check) = abs(dot_product(Hall(:,idir_check), ctmp / dsqrt(sum(ctmp**2))))
                else
                    h_ax(idir_check) = 0D0
                end if
                do i = 1, natm
                    f3 = matmul(Hall_inv, (/ a_in(i)%x, a_in(i)%y, a_in(i)%z /))
                    fvals(i) = f3(idir_check) - floor(f3(idir_check))
                end do
                do i = 1, natm - 1
                    do j = i + 1, natm
                        if (fvals(j) < fvals(i)) then
                            ftmp = fvals(i); fvals(i) = fvals(j); fvals(j) = ftmp
                        end if
                    end do
                end do
                gap_max = -1D0
                do i = 1, natm
                    if (i < natm) then
                        gap_cur = fvals(i+1) - fvals(i)
                    else
                        gap_cur = (fvals(1) + 1D0) - fvals(natm)
                    end if
                    if (gap_cur > gap_max) gap_max = gap_cur
                end do
                gap_ax(idir_check) = gap_max * h_ax(idir_check) * b2a
            end do
            if (gap_ax(iaxis) < 3.0D0) then
                do idir_check = 1, 3
                    if (idir_check /= iaxis .and. gap_ax(idir_check) > 5.0D0) then
                        if (vac_hint_axis == 0 .or. gap_ax(idir_check) > gap_ax(vac_hint_axis)) then
                            vac_hint_axis = idir_check
                        end if
                    end if
                end do
            end if
        end block
    end if

    !Unwrap slab across largest circular vacuum gap along stacking axis v3 (for 3D periodic input)
    f_cut = 0D0
    if (ifpbc_in == 3) then
        allocate(f_dir(natm), f_ord(natm))
        do i = 1, natm
            f3 = matmul(H3_inv, (/ a_in(i)%x, a_in(i)%y, a_in(i)%z /))
            f_dir(i) = f3(3) - floor(f3(3))
            f_ord(i) = f_dir(i)
        end do
        do i = 1, natm - 1
            do j = i + 1, natm
                if (f_ord(j) < f_ord(i)) then
                    ftmp = f_ord(i); f_ord(i) = f_ord(j); f_ord(j) = ftmp
                end if
            end do
        end do
        gap_max = -1D0
        kmax = natm
        do i = 1, natm
            if (i < natm) then
                gap_cur = f_ord(i+1) - f_ord(i)
            else
                gap_cur = (f_ord(1) + 1D0) - f_ord(natm)
            end if
            if (gap_cur > gap_max) then
                gap_max = gap_cur
                kmax = i
            end if
        end do
        f_cut = f_ord(kmax) + 0.5D0 * gap_max
        f_cut = f_cut - floor(f_cut)
        deallocate(f_ord)
    end if

    !Rigid alignment: v1 -> +X, v2 in XY (v2y > 0), outward normal nhat -> +Z
    call ct_align_rotmat(H3, Rmat, H_al)
    L2d(1:2, 1) = H_al(1:2, 1)
    L2d(1:2, 2) = H_al(1:2, 2)

    !If flipping slab upside down: proper 3D 180 deg rotation around X-axis: (x,y,z) -> (x,-y,-z)
    !Negating v2_flipped preserves the exact same 2D lattice while keeping det(L2d) > 0
    if (iflip == 1) then
        L2d(1, 2) = -L2d(1, 2)
    end if

    detL2 = L2d(1,1)*L2d(2,2) - L2d(1,2)*L2d(2,1)
    L2_inv(1,1) =  L2d(2,2) / detL2
    L2_inv(1,2) = -L2d(1,2) / detL2
    L2_inv(2,1) = -L2d(2,1) / detL2
    L2_inv(2,2) =  L2d(1,1) / detL2

    allocate(uv_2d(2, natm), z_rel(natm))
    zmin_v = 1D30; zmax_v = -1D30
    do i = 1, natm
        r0 = (/ a_in(i)%x, a_in(i)%y, a_in(i)%z /)
        if (ifpbc_in == 3) then
            f3 = matmul(H3_inv, r0)
            !Bring into [0,1)^3 first, then shift along v3 across f_cut so slab is strictly contiguous
            r_unw = (f3(1) - floor(f3(1))) * v1 + (f3(2) - floor(f3(2))) * v2
            swrap = floor((f3(3) - floor(f3(3))) - f_cut + 1D-7)
            r_unw = r_unw + ((f3(3) - floor(f3(3))) - dble(swrap)) * v3
        else
            r_unw = r0
        end if
        r_al = matmul(Rmat, r_unw)
        if (iflip == 1) then
            r_al(2) = -r_al(2)
            r_al(3) = -r_al(3)
        end if
        uv_2d(:, i) = matmul(L2_inv, r_al(1:2))
        do k = 1, 2
            uv_2d(k, i) = uv_2d(k, i) - floor(uv_2d(k, i))
            if (abs(uv_2d(k, i)) < 1D-10 .or. abs(uv_2d(k, i) - 1D0) < 1D-10) uv_2d(k, i) = 0D0
        end do
        z_rel(i) = r_al(3)
        if (z_rel(i) < zmin_v) zmin_v = z_rel(i)
        if (z_rel(i) > zmax_v) zmax_v = z_rel(i)
    end do
    z_rel(:) = z_rel(:) - zmin_v
    thick_bohr = zmax_v - zmin_v
    if (allocated(f_dir)) deallocate(f_dir)
    end subroutine

    !!--- 2D Gauss reduction on a 2x2 column lattice matrix (preserving det > 0)
    pure subroutine ht_gauss_2d_mat(L_in, L_red, U_out)
    double precision, intent(in) :: L_in(2,2)
    double precision, intent(out) :: L_red(2,2)
    integer, intent(out) :: U_out(2,2)
    double precision :: u1(2), u2(2), vtmp(2), u2n(2), n1, n2, n2n
    integer :: iter, mu, itmp(2)

    u1 = L_in(:,1); u2 = L_in(:,2)
    U_out = reshape((/ 1, 0, 0, 1 /), (/ 2, 2 /))
    do iter = 1, 500
        n1 = u1(1)*u1(1) + u1(2)*u1(2)
        n2 = u2(1)*u2(1) + u2(2)*u2(2)
        if (n2 < n1 - 1D-12 * max(n1, 1D0)) then
            vtmp = u1; u1 = u2; u2 = vtmp
            itmp = U_out(:,1); U_out(:,1) = U_out(:,2); U_out(:,2) = itmp
            n1 = u1(1)*u1(1) + u1(2)*u1(2)
            n2 = u2(1)*u2(1) + u2(2)*u2(2)
        end if
        if (n1 < 1D-16) exit
        mu = nint((u1(1)*u2(1) + u1(2)*u2(2)) / n1)
        if (mu == 0) exit
        u2n = u2 - dble(mu) * u1
        n2n = u2n(1)*u2n(1) + u2n(2)*u2n(2)
        if (n2n >= n2 - 1D-12 * n1) exit
        u2 = u2n
        U_out(:,2) = U_out(:,2) - mu * U_out(:,1)
    end do
    if (U_out(1,1)*U_out(2,2) - U_out(1,2)*U_out(2,1) < 0) then
        u2 = -u2
        U_out(:,2) = -U_out(:,2)
    end if
    L_red(:,1) = u1
    L_red(:,2) = u2
    end subroutine

    !!--- Angle (deg) between two 2D vectors
    pure double precision function ht_vecang_2d(v1, v2)
    double precision, intent(in) :: v1(2), v2(2)
    double precision :: n1, n2, cval
    n1 = dsqrt(v1(1)*v1(1) + v1(2)*v1(2))
    n2 = dsqrt(v2(1)*v2(1) + v2(2)*v2(2))
    if (n1 < 1D-15 .or. n2 < 1D-15) then
        ht_vecang_2d = 0D0
        return
    end if
    cval = (v1(1)*v2(1) + v1(2)*v2(2)) / (n1 * n2)
    cval = max(-1D0, min(1D0, cval))
    ht_vecang_2d = dacos(cval) * 180D0 / pi
    end function

    !!--- 2D point-group rotational symmetry order of a 2D Bravais lattice (6=hex, 4=square, 2=other)
    pure integer function ht_lat_sym_order(L_in)
    double precision, intent(in) :: L_in(2,2)
    double precision :: Lred(2,2), l1, l2, gam
    integer :: Utmp(2,2)
    call ht_gauss_2d_mat(L_in, Lred, Utmp)
    l1 = dsqrt(Lred(1,1)**2 + Lred(2,1)**2)
    l2 = dsqrt(Lred(1,2)**2 + Lred(2,2)**2)
    gam = ht_vecang_2d(Lred(:,1), Lred(:,2))
    if (abs(l1 - l2) < 1D-3 * max(l1, 1D0)) then
        if (abs(gam - 60D0) < 0.1D0 .or. abs(gam - 120D0) < 0.1D0) then
            ht_lat_sym_order = 6
        else if (abs(gam - 90D0) < 0.1D0) then
            ht_lat_sym_order = 4
        else
            ht_lat_sym_order = 2
        end if
    else
        ht_lat_sym_order = 2
    end if
    end function

    !!--- Principal Biot strains (eps1, eps2, rms, max) of a 2x2 deformation matrix F (det > 0)
    pure subroutine ht_biot_strain(F, eps1, eps2, eps_rms, eps_max)
    double precision, intent(in) :: F(2,2)
    double precision, intent(out) :: eps1, eps2, eps_rms, eps_max
    double precision :: Atr, Bsk, Dnorm, cth, sth, U11, U22, U12, e11, e22, e12, tr2, diff2, rad

    Atr = F(1,1) + F(2,2)
    Bsk = F(2,1) - F(1,2)
    Dnorm = dsqrt(Atr*Atr + Bsk*Bsk)
    if (Dnorm < 1D-15) then
        eps1 = 1D0; eps2 = 1D0; eps_rms = 1D0; eps_max = 1D0
        return
    end if
    cth = Atr / Dnorm
    sth = Bsk / Dnorm
    U11 = F(1,1)*cth - F(1,2)*sth
    U22 = F(2,1)*sth + F(2,2)*cth
    U12 = 0.5D0 * ((F(1,1)*sth + F(1,2)*cth) + (F(2,1)*cth - F(2,2)*sth))
    e11 = U11 - 1D0
    e22 = U22 - 1D0
    e12 = U12
    tr2 = 0.5D0 * (e11 + e22)
    diff2 = 0.5D0 * (e11 - e22)
    rad = dsqrt(diff2*diff2 + e12*e12)
    eps1 = tr2 + rad
    eps2 = tr2 - rad
    eps_max = max(abs(eps1), abs(eps2))
    eps_rms = dsqrt(0.5D0 * (eps1*eps1 + eps2*eps2))
    end subroutine

    !!--- Exact 2D polar decomposition F = H_A * H_B^-1 = U * R(theta) and target common lattice
    pure subroutine ht_polar_match(H_A, H_B, istrain_mode, H_com, theta_deg, &
                                   eps_rms, eps_max, epsA_rms, epsA_max, epsB_rms, epsB_max, &
                                   epsA1, epsA2, epsB1, epsB2)
    double precision, intent(in) :: H_A(2,2), H_B(2,2)
    integer, intent(in) :: istrain_mode
    double precision, intent(out) :: H_com(2,2), theta_deg, eps_rms, eps_max
    double precision, intent(out) :: epsA_rms, epsA_max, epsB_rms, epsB_max
    double precision, intent(out) :: epsA1, epsA2, epsB1, epsB2
    double precision :: detB, detA, HB_inv(2,2), HA_inv(2,2), F(2,2), R(2,2), HB_rot(2,2), FA(2,2), FB(2,2)
    double precision :: Atr, Bsk, Dnorm, cth, sth

    detB = H_B(1,1)*H_B(2,2) - H_B(1,2)*H_B(2,1)
    HB_inv(1,1) =  H_B(2,2) / detB; HB_inv(1,2) = -H_B(1,2) / detB
    HB_inv(2,1) = -H_B(2,1) / detB; HB_inv(2,2) =  H_B(1,1) / detB
    F = matmul(H_A, HB_inv)

    Atr = F(1,1) + F(2,2)
    Bsk = F(2,1) - F(1,2)
    Dnorm = dsqrt(Atr*Atr + Bsk*Bsk)
    cth = Atr / Dnorm
    sth = Bsk / Dnorm
    theta_deg = datan2(Bsk, Atr) * 180D0 / pi

    R(1,1) = cth; R(1,2) = -sth
    R(2,1) = sth; R(2,2) =  cth
    HB_rot = matmul(R, H_B)

    if (istrain_mode == 1) then
        !Fix A (substrate), strain B
        H_com = H_A
        epsA1 = 0D0; epsA2 = 0D0; epsA_rms = 0D0; epsA_max = 0D0
        call ht_biot_strain(F, epsB1, epsB2, epsB_rms, epsB_max)
        eps_rms = epsB_rms
        eps_max = epsB_max
    else if (istrain_mode == 2) then
        !Fix B, strain A
        H_com = HB_rot
        detA = H_A(1,1)*H_A(2,2) - H_A(1,2)*H_A(2,1)
        HA_inv(1,1) =  H_A(2,2) / detA; HA_inv(1,2) = -H_A(1,2) / detA
        HA_inv(2,1) = -H_A(2,1) / detA; HA_inv(2,2) =  H_A(1,1) / detA
        FA = matmul(HB_rot, HA_inv)
        call ht_biot_strain(FA, epsA1, epsA2, epsA_rms, epsA_max)
        epsB1 = 0D0; epsB2 = 0D0; epsB_rms = 0D0; epsB_max = 0D0
        eps_rms = epsA_rms
        eps_max = epsA_max
    else
        !Average lattice: H_com = 0.5*(H_A + R*H_B)
        H_com = 0.5D0 * (H_A + HB_rot)
        detA = H_A(1,1)*H_A(2,2) - H_A(1,2)*H_A(2,1)
        HA_inv(1,1) =  H_A(2,2) / detA; HA_inv(1,2) = -H_A(1,2) / detA
        HA_inv(2,1) = -H_A(2,1) / detA; HA_inv(2,2) =  H_A(1,1) / detA
        FA = matmul(H_com, HA_inv)
        FB = matmul(H_com, HB_inv)
        call ht_biot_strain(FA, epsA1, epsA2, epsA_rms, epsA_max)
        call ht_biot_strain(FB, epsB1, epsB2, epsB_rms, epsB_max)
        eps_rms = dsqrt(0.5D0 * (epsA_rms*epsA_rms + epsB_rms*epsB_rms))
        eps_max = max(epsA_max, epsB_max)
    end if
    end subroutine

    !!--- Enumerate canonical 2D column-HNF sublattices up to index N_max, Gauss-reduced & sorted by a per N bucket
    subroutine ht_enum_sublattices(L_in, N_max, max_aspect, n_tot, sub_M, sub_L, sub_a, sub_b, buck_s, buck_e)
    double precision, intent(in) :: L_in(2,2), max_aspect
    integer, intent(in) :: N_max
    integer, intent(out) :: n_tot
    integer, allocatable, intent(out) :: sub_M(:,:,:), buck_s(:), buck_e(:)
    double precision, allocatable, intent(out) :: sub_L(:,:,:), sub_a(:), sub_b(:)
    integer :: N, ii, kk, jj, cap, idx, gap, p, q, bs, be, nbuck
    integer :: H2(2,2), U2(2,2), P2(2,2), Mtmp(2,2)
    double precision :: Lraw(2,2), Lred(2,2), la, lb, Ltmp(2,2), atmp, btmp

    !Exact count of all HNF matrices up to N_max gives tight upper bound on capacity
    cap = 0
    do N = 1, N_max
        do ii = 1, N
            if (mod(N, ii) == 0) cap = cap + ii
        end do
    end do
    cap = max(cap, 1)

    allocate(sub_M(2, 2, cap), sub_L(2, 2, cap), sub_a(cap), sub_b(cap))
    allocate(buck_s(N_max), buck_e(N_max))

    n_tot = 0
    do N = 1, N_max
        buck_s(N) = n_tot + 1
        do ii = 1, N
            if (mod(N, ii) /= 0) cycle
            kk = N / ii
            do jj = 0, ii - 1
                H2(1,1) = ii; H2(1,2) = jj
                H2(2,1) = 0;  H2(2,2) = kk
                Lraw = matmul(L_in, dble(H2))
                call ht_gauss_2d_mat(Lraw, Lred, U2)
                la = dsqrt(Lred(1,1)**2 + Lred(2,1)**2)
                lb = dsqrt(Lred(1,2)**2 + Lred(2,2)**2)
                if (la < 1D-12 .or. lb / la > max_aspect) cycle
                P2 = matmul(H2, U2)
                n_tot = n_tot + 1
                sub_M(:, :, n_tot) = transpose(P2)
                sub_L(:, :, n_tot) = Lred
                sub_a(n_tot) = la
                sub_b(n_tot) = lb
            end do
        end do
        buck_e(N) = n_tot

        !Shellsort bucket [buck_s(N)..buck_e(N)] by sub_a ascending for fast binary search
        bs = buck_s(N); be = buck_e(N)
        nbuck = be - bs + 1
        if (nbuck > 1) then
            gap = 1
            do while (gap < nbuck / 3)
                gap = 3 * gap + 1
            end do
            do while (gap >= 1)
                do p = bs + gap, be
                    atmp = sub_a(p); btmp = sub_b(p)
                    Mtmp = sub_M(:, :, p); Ltmp = sub_L(:, :, p)
                    q = p
                    do while (q >= bs + gap)
                        if (sub_a(q - gap) <= atmp) exit
                        sub_a(q) = sub_a(q - gap)
                        sub_b(q) = sub_b(q - gap)
                        sub_M(:, :, q) = sub_M(:, :, q - gap)
                        sub_L(:, :, q) = sub_L(:, :, q - gap)
                        q = q - gap
                    end do
                    sub_a(q) = atmp; sub_b(q) = btmp
                    sub_M(:, :, q) = Mtmp; sub_L(:, :, q) = Ltmp
                end do
                gap = gap / 3
            end do
        end if
    end do
    end subroutine

    !!--- Zur-McGill (1984) 2D lattice matching search with exact polar-decomposition strain & deduplication
    subroutine ht_search_matches(L_A, L_B, nA, nB, areaA_A2, areaB_A2, &
                                 max_eps, max_atoms, max_area_A2, istrain_mode, &
                                 igam_mode, gam_lo, gam_hi, itwist_mode, twist_tgt, twist_tol, &
                                 max_cand, ncand, c_NA, c_NB, c_MA, c_MB, c_area, c_a, c_b, c_gam, &
                                 c_twist, c_erms, c_emax, c_eArms, c_eAmax, c_eBrms, c_eBmax, &
                                 c_eA1, c_eA2, c_eB1, c_eB2, c_pareto, icapped_mult)
    double precision, intent(in) :: L_A(2,2), L_B(2,2), areaA_A2, areaB_A2
    double precision, intent(in) :: max_eps, max_area_A2, gam_lo, gam_hi, twist_tgt, twist_tol
    integer, intent(in) :: nA, nB, max_atoms, istrain_mode, igam_mode, itwist_mode, max_cand
    integer, intent(out) :: ncand, icapped_mult
    integer, intent(out) :: c_NA(max_cand), c_NB(max_cand), c_MA(2,2,max_cand), c_MB(2,2,max_cand)
    double precision, intent(out) :: c_area(max_cand), c_a(max_cand), c_b(max_cand), c_gam(max_cand)
    double precision, intent(out) :: c_twist(max_cand), c_erms(max_cand), c_emax(max_cand)
    double precision, intent(out) :: c_eArms(max_cand), c_eAmax(max_cand), c_eBrms(max_cand), c_eBmax(max_cand)
    double precision, intent(out) :: c_eA1(max_cand), c_eA2(max_cand), c_eB1(max_cand), c_eB2(max_cand)
    logical, intent(out) :: c_pareto(max_cand)
    integer, parameter :: N_mult_hardcap = 200
    double precision, parameter :: max_aspect = 10.0D0
    integer :: U8(2, 2, 8)
    integer :: N_A_max, N_B_max, ntotA, ntotB, mA, mB, ia, ib, ku, lo, hi, mid, ib_lo, ib_hi
    integer :: nsymA, nsymB, isym_deg, g_row1, g_row2, g_minors, W24(2,4), m_ij, ic, jc, kc, iworst
    integer :: MA_cur(2,2), MB_cur(2,2), natm_cur, natm_jc, ci, cj
    integer, allocatable :: subA_M(:,:,:), subB_M(:,:,:), bsA(:), beA(:), bsB(:), beB(:)
    double precision, allocatable :: subA_L(:,:,:), subB_L(:,:,:), subA_a(:), subA_b(:), subB_a(:), subB_b(:)
    double precision :: tol_tot, area_tol, sratio_min, sratio_max, aA, bA, a_lo, a_hi, b_lo, b_hi
    double precision :: H_A(2,2), H_B(2,2), H_com(2,2), l1B, l2B, a_c, b_c, gam_c, area_c, th_deg, th_sym
    double precision :: erms, emax, eArms, eAmax, eBrms, eBmax, eA1, eA2, eB1, eB2, dth, g_ang, worst_erms
    logical :: is_dup, ok_gam, ok_tw, par_init, is_new_par

    !8 unimodular SL(2,Z) boundary matrices covering Gauss fundamental-domain degeneracies (all det = +1)
    U8(:,:,1) = reshape((/  1,  0,  0,  1 /), (/ 2, 2 /))
    U8(:,:,2) = reshape((/  0,  1, -1,  0 /), (/ 2, 2 /))
    U8(:,:,3) = reshape((/  1,  0, -1,  1 /), (/ 2, 2 /))
    U8(:,:,4) = reshape((/  1,  0,  1,  1 /), (/ 2, 2 /))
    U8(:,:,5) = reshape((/ -1,  1, -1,  0 /), (/ 2, 2 /))
    U8(:,:,6) = reshape((/  0,  1, -1,  1 /), (/ 2, 2 /))
    U8(:,:,7) = reshape((/  1,  1, -1,  0 /), (/ 2, 2 /))
    U8(:,:,8) = reshape((/  0,  1, -1, -1 /), (/ 2, 2 /))

    ncand = 0
    icapped_mult = 0
    c_pareto = .false.
    par_init = .false.

    if (nA + nB > max_atoms) return

    !In average-strain mode (3), each layer takes ~half the mismatch, so total mismatch can be ~2*max_eps
    if (istrain_mode == 3) then
        tol_tot = min(0.45D0, 2.2D0 * max_eps + 0.005D0)
    else
        tol_tot = min(0.45D0, max_eps + 0.005D0)
    end if
    sratio_min = (1D0 - tol_tot)**2
    sratio_max = (1D0 + tol_tot)**2
    area_tol = sratio_max - 1D0

    !Tight bounds on area multipliers N_A and N_B from max_atoms and optional max_area
    N_A_max = int(floor(dble(max_atoms) / (dble(nA) + dble(nB) * (areaA_A2 / areaB_A2) * sratio_min)))
    N_B_max = int(floor(dble(max_atoms) / (dble(nB) + dble(nA) * (areaB_A2 / areaA_A2) * sratio_min)))
    N_A_max = min(N_A_max, (max_atoms - nB) / nA)
    N_B_max = min(N_B_max, (max_atoms - nA) / nB)
    if (max_area_A2 > 1D-6) then
        N_A_max = min(N_A_max, max(1, int(floor((max_area_A2 * sratio_max) / areaA_A2))))
        N_B_max = min(N_B_max, max(1, int(floor((max_area_A2 * sratio_max) / areaB_A2))))
    end if
    if (N_A_max > N_mult_hardcap) then
        N_A_max = N_mult_hardcap
        icapped_mult = 1
    end if
    if (N_B_max > N_mult_hardcap) then
        N_B_max = N_mult_hardcap
        icapped_mult = 1
    end if
    if (N_A_max < 1 .or. N_B_max < 1) return

    !Lattice rotational symmetry equivalence period for twist deduplication
    nsymA = ht_lat_sym_order(L_A)
    nsymB = ht_lat_sym_order(L_B)
    isym_deg = ct_gcd2(360 / nsymA, 360 / nsymB)

    call ht_enum_sublattices(L_A, N_A_max, max_aspect, ntotA, subA_M, subA_L, subA_a, subA_b, bsA, beA)
    call ht_enum_sublattices(L_B, N_B_max, max_aspect, ntotB, subB_M, subB_L, subB_a, subB_b, bsB, beB)

    do mA = 1, N_A_max
        if (bsA(mA) > beA(mA)) cycle
        do mB = 1, N_B_max
            if (bsB(mB) > beB(mB)) cycle
            natm_cur = mA * nA + mB * nB
            if (natm_cur > max_atoms) cycle
            if (max_area_A2 > 1D-6 .and. min(dble(mA)*areaA_A2, dble(mB)*areaB_A2) > max_area_A2 * 1.001D0) cycle
            if (abs(dble(mA)*areaA_A2 - dble(mB)*areaB_A2) / min(dble(mA)*areaA_A2, dble(mB)*areaB_A2) > area_tol) cycle

            do ia = bsA(mA), beA(mA)
                aA = subA_a(ia)
                bA = subA_b(ia)
                a_lo = aA / (1D0 + tol_tot) - 1D-6
                a_hi = aA / (1D0 - tol_tot) + 1D-6
                b_lo = bA / (1D0 + tol_tot) - 1D-6
                b_hi = bA / (1D0 - tol_tot) + 1D-6

                !Binary search lower bound ib_lo in sorted bucket [bsB(mB)..beB(mB)]
                lo = bsB(mB); hi = beB(mB) + 1
                do while (lo < hi)
                    mid = (lo + hi) / 2
                    if (subB_a(mid) < a_lo) then
                        lo = mid + 1
                    else
                        hi = mid
                    end if
                end do
                ib_lo = lo
                if (ib_lo > beB(mB)) cycle

                !Binary search upper bound ib_hi
                lo = ib_lo; hi = beB(mB) + 1
                do while (lo < hi)
                    mid = (lo + hi) / 2
                    if (subB_a(mid) <= a_hi) then
                        lo = mid + 1
                    else
                        hi = mid
                    end if
                end do
                ib_hi = lo - 1
                if (ib_hi < ib_lo) cycle

                do ib = ib_lo, ib_hi
                    if (subB_b(ib) < b_lo .or. subB_b(ib) > b_hi) cycle

                    do ku = 1, 8
                        H_A = subA_L(:, :, ia)
                        H_B = matmul(subB_L(:, :, ib), dble(U8(:,:,ku)))
                        l1B = dsqrt(H_B(1,1)**2 + H_B(2,1)**2)
                        l2B = dsqrt(H_B(1,2)**2 + H_B(2,2)**2)
                        if (l1B < a_lo .or. l1B > a_hi .or. l2B < b_lo .or. l2B > b_hi) cycle

                        call ht_polar_match(H_A, H_B, istrain_mode, H_com, th_deg, &
                                            erms, emax, eArms, eAmax, eBrms, eBmax, &
                                            eA1, eA2, eB1, eB2)
                        if (emax > max_eps + 1D-10) cycle

                        MA_cur = subA_M(:, :, ia)
                        MB_cur = matmul(transpose(U8(:,:,ku)), subB_M(:, :, ib))

                        !Standardize hexagonal 60 deg -> 120 deg simultaneously on H_com, M_A, M_B
                        a_c = dsqrt(H_com(1,1)**2 + H_com(2,1)**2) * b2a
                        b_c = dsqrt(H_com(1,2)**2 + H_com(2,2)**2) * b2a
                        gam_c = ht_vecang_2d(H_com(:,1), H_com(:,2))
                        if (abs(a_c - b_c) < 1D-2 * max(a_c, 1D0) .and. abs(gam_c - 60D0) < 0.5D0) then
                            H_com(:,2) = H_com(:,2) - H_com(:,1)
                            MA_cur(2,:) = MA_cur(2,:) - MA_cur(1,:)
                            MB_cur(2,:) = MB_cur(2,:) - MB_cur(1,:)
                            b_c = dsqrt(H_com(1,2)**2 + H_com(2,2)**2) * b2a
                            gam_c = ht_vecang_2d(H_com(:,1), H_com(:,2))
                        end if
                        area_c = abs(H_com(1,1)*H_com(2,2) - H_com(1,2)*H_com(2,1)) * b2a * b2a
                        if (max_area_A2 > 1D-6 .and. area_c > max_area_A2 + 1D-4) cycle

                        !Cell angle gamma filter
                        ok_gam = .true.
                        if (igam_mode == 2) then
                            ok_gam = (abs(gam_c - 90D0) <= 0.5D0)
                        else if (igam_mode == 3) then
                            ok_gam = (abs(gam_c - 60D0) <= 0.5D0 .or. abs(gam_c - 120D0) <= 0.5D0)
                        else if (igam_mode == 4) then
                            ok_gam = (gam_c >= gam_lo - 1D-4 .and. gam_c <= gam_hi + 1D-4)
                        end if
                        if (.not. ok_gam) cycle

                        !Fold twist angle into canonical symmetry range [-sym/2, +sym/2]
                        th_sym = th_deg - dble(isym_deg) * dble(nint(th_deg / dble(isym_deg)))
                        if (abs(th_sym + 0.5D0 * dble(isym_deg)) < 1D-5) th_sym = 0.5D0 * dble(isym_deg)
                        if (abs(th_sym) < 1D-5) th_sym = 0D0

                        !Twist angle constraint filter
                        if (itwist_mode == 2) then
                            dth = th_sym - twist_tgt
                            dth = dth - dble(isym_deg) * dble(nint(dth / dble(isym_deg)))
                            ok_tw = (abs(dth) <= twist_tol + 1D-5)
                            if (.not. ok_tw) cycle
                        end if

                        !Prune trivial non-primitive supercell repetitions along a' or b'
                        g_row1 = ct_gcd2(ct_gcd2(MA_cur(1,1), MA_cur(1,2)), ct_gcd2(MB_cur(1,1), MB_cur(1,2)))
                        g_row2 = ct_gcd2(ct_gcd2(MA_cur(2,1), MA_cur(2,2)), ct_gcd2(MB_cur(2,1), MB_cur(2,2)))
                        if (g_row1 > 1 .or. g_row2 > 1) cycle

                        !Exact 6-minor theorem: g_minors > 1 iff (M_A, M_B) = C*(M_A', M_B') is a non-primitive supercell
                        !Keep all truly primitive heterostructures (g_minors == 1), plus small exact-orthogonal (90 deg) cells
                        W24(:,1:2) = MA_cur
                        W24(:,3:4) = MB_cur
                        g_minors = 0
                        do ci = 1, 3
                            do cj = ci + 1, 4
                                m_ij = W24(1,ci)*W24(2,cj) - W24(2,ci)*W24(1,cj)
                                g_minors = ct_gcd2(g_minors, m_ij)
                            end do
                        end do
                        if (g_minors > 1) then
                            if (.not. (abs(gam_c - 90D0) <= 0.5D0 .and. (igam_mode == 2 .or. g_minors == 2))) cycle
                        end if

                        !Symmetry deduplication & pruning of identical-shape higher multiples
                        is_dup = .false.
                        do ic = 1, ncand
                            dth = th_sym - c_twist(ic)
                            dth = dth - dble(isym_deg) * dble(nint(dth / dble(isym_deg)))
                            if (abs(dth) > 0.1D0) cycle
                            if (abs(erms - c_erms(ic)) > 1D-4 .or. abs(emax - c_emax(ic)) > 1D-4) cycle

                            !Exact symmetry equivalent (same mA, mB, a, b, gamma, strain, twist)
                            g_ang = min(abs(gam_c - c_gam(ic)), abs(gam_c - (180D0 - c_gam(ic))))
                            if (mA == c_NA(ic) .and. mB == c_NB(ic) .and. &
                                abs(min(a_c, b_c) - min(c_a(ic), c_b(ic))) < 1D-2 .and. &
                                abs(max(a_c, b_c) - max(c_a(ic), c_b(ic))) < 1D-2 .and. g_ang < 0.2D0) then
                                is_dup = .true.
                                !Prefer canonical representative: smaller |twist|, or gamma closer to 90/120
                                if (abs(th_sym) < abs(c_twist(ic)) - 1D-3 .or. &
                                   (abs(abs(th_sym) - abs(c_twist(ic))) <= 1D-3 .and. gam_c > c_gam(ic) + 1D-2)) then
                                    c_MA(:,:,ic) = MA_cur; c_MB(:,:,ic) = MB_cur
                                    c_area(ic) = area_c; c_a(ic) = a_c; c_b(ic) = b_c; c_gam(ic) = gam_c
                                    c_twist(ic) = th_sym; c_erms(ic) = erms; c_emax(ic) = emax
                                    c_eArms(ic) = eArms; c_eAmax(ic) = eAmax; c_eBrms(ic) = eBrms; c_eBmax(ic) = eBmax
                                    c_eA1(ic) = eA1; c_eA2(ic) = eA2; c_eB1(ic) = eB1; c_eB2(ic) = eB2
                                end if
                                exit
                            end if

                            !Prune non-primitive same-shape multiple of a smaller match (e.g. sqrt7xsqrt7 0-deg tBLG)
                            if (mA > c_NA(ic) .and. mB > c_NB(ic) .and. &
                                mod(mA, c_NA(ic)) == 0 .and. mod(mB, c_NB(ic)) == 0 .and. &
                                mA / c_NA(ic) == mB / c_NB(ic) .and. g_ang < 0.2D0 .and. &
                                abs((max(a_c, b_c)/min(a_c, b_c)) - (max(c_a(ic), c_b(ic))/min(c_a(ic), c_b(ic)))) < 1D-2) then
                                is_dup = .true.
                                exit
                            end if
                        end do
                        if (is_dup) cycle

                        !Insert candidate with Pareto-preserving eviction (never evicts Pareto-optimal matches!)
                        if (ncand < max_cand) then
                            ncand = ncand + 1
                            ic = ncand
                        else
                            if (.not. par_init) then
                                do jc = 1, ncand
                                    c_pareto(jc) = .true.
                                    natm_jc = c_NA(jc)*nA + c_NB(jc)*nB
                                    do kc = 1, ncand
                                        if (kc == jc) cycle
                                        if ((c_NA(kc)*nA + c_NB(kc)*nB <= natm_jc .and. c_erms(kc) < c_erms(jc) - 1D-5) .or. &
                                            (c_NA(kc)*nA + c_NB(kc)*nB <  natm_jc .and. c_erms(kc) <= c_erms(jc) + 1D-5)) then
                                            c_pareto(jc) = .false.
                                            exit
                                        end if
                                    end do
                                end do
                                par_init = .true.
                            end if

                            is_new_par = .true.
                            iworst = 0
                            worst_erms = -1D0
                            do jc = 1, ncand
                                natm_jc = c_NA(jc)*nA + c_NB(jc)*nB
                                if ((natm_jc <= natm_cur .and. c_erms(jc) < erms - 1D-5) .or. &
                                    (natm_jc <  natm_cur .and. c_erms(jc) <= erms + 1D-5)) then
                                    is_new_par = .false.
                                end if
                                if (.not. c_pareto(jc)) then
                                    if (iworst == 0 .or. c_erms(jc) > worst_erms + 1D-8 .or. &
                                       (abs(c_erms(jc) - worst_erms) <= 1D-8 .and. &
                                        natm_jc > c_NA(iworst)*nA + c_NB(iworst)*nB)) then
                                        iworst = jc
                                        worst_erms = c_erms(jc)
                                    end if
                                end if
                            end do
                            if (iworst == 0) then
                                iworst = 1; worst_erms = c_erms(1)
                                do jc = 2, ncand
                                    if (c_erms(jc) > worst_erms + 1D-8) then
                                        iworst = jc; worst_erms = c_erms(jc)
                                    end if
                                end do
                            end if
                            if (.not. is_new_par) then
                                if (erms > worst_erms + 1D-8 .or. &
                                   (abs(erms - worst_erms) <= 1D-8 .and. &
                                    natm_cur >= c_NA(iworst)*nA + c_NB(iworst)*nB)) cycle
                            end if
                            ic = iworst
                            c_pareto(ic) = is_new_par
                            if (is_new_par) then
                                do kc = 1, ncand
                                    if (kc == ic .or. .not. c_pareto(kc)) cycle
                                    natm_jc = c_NA(kc)*nA + c_NB(kc)*nB
                                    if ((natm_cur <= natm_jc .and. erms < c_erms(kc) - 1D-5) .or. &
                                        (natm_cur <  natm_jc .and. erms <= c_erms(kc) + 1D-5)) then
                                        c_pareto(kc) = .false.
                                    end if
                                end do
                            end if
                        end if

                        c_NA(ic) = mA; c_NB(ic) = mB
                        c_MA(:,:,ic) = MA_cur; c_MB(:,:,ic) = MB_cur
                        c_area(ic) = area_c; c_a(ic) = a_c; c_b(ic) = b_c; c_gam(ic) = gam_c
                        c_twist(ic) = th_sym; c_erms(ic) = erms; c_emax(ic) = emax
                        c_eArms(ic) = eArms; c_eAmax(ic) = eAmax; c_eBrms(ic) = eBrms; c_eBmax(ic) = eBmax
                        c_eA1(ic) = eA1; c_eA2(ic) = eA2; c_eB1(ic) = eB1; c_eB2(ic) = eB2
                    end do
                end do
            end do
        end do
    end do

    !Mark Pareto-optimal candidates (trade-off between minimal total atoms and minimal RMS strain)
    do ic = 1, ncand
        c_pareto(ic) = .true.
        natm_cur = c_NA(ic) * nA + c_NB(ic) * nB
        do jc = 1, ncand
            if (jc == ic) cycle
            if ((c_NA(jc)*nA + c_NB(jc)*nB <= natm_cur .and. c_erms(jc) < c_erms(ic) - 1D-5) .or. &
                (c_NA(jc)*nA + c_NB(jc)*nB <  natm_cur .and. c_erms(jc) <= c_erms(ic) + 1D-5)) then
                c_pareto(ic) = .false.
                exit
            end if
        end do
    end do

    deallocate(subA_M, subB_M, subA_L, subB_L, subA_a, subA_b, subB_a, subB_b, bsA, beA, bsB, beB)
    end subroutine

    !!--- Populate 2D supercell atoms via exact HNF coset enumeration and map onto target aligned 2D lattice
    subroutine ht_populate_2d_layer(L_orig, M_row, H_target, natm_in, a_in, uv_in, z_rel_in, &
                                    irot180, du_sh, dv_sh, z_base_bohr, a_out, n_out)
    integer, intent(in) :: M_row(2,2), natm_in, irot180
    double precision, intent(in) :: L_orig(2,2), H_target(2,2), uv_in(2, natm_in), z_rel_in(natm_in)
    double precision, intent(in) :: du_sh, dv_sh, z_base_bohr
    type(atomtype), intent(in) :: a_in(natm_in)
    type(atomtype), allocatable, intent(out) :: a_out(:)
    integer, intent(out) :: n_out
    integer :: P3(3,3), Hnf(3,3), Nmult, t1, t2, iatm, icen, i, j, k, m
    integer, allocatable :: zord(:)
    double precision :: H_sup(2,2), H_sup_inv(2,2), detS, r2(2), uv_new(2), xy_new(2)
    type(atomtype), allocatable :: a_tmp_loc(:)

    P3 = 0
    P3(1:2, 1:2) = transpose(M_row)
    P3(3, 3) = 1
    call ct_hnf_3xn(3, P3, Hnf)
    Nmult = Hnf(1,1) * Hnf(2,2)
    n_out = natm_in * Nmult
    allocate(a_tmp_loc(n_out), a_out(n_out), zord(n_out))

    H_sup = matmul(L_orig, dble(transpose(M_row)))
    detS = H_sup(1,1)*H_sup(2,2) - H_sup(1,2)*H_sup(2,1)
    H_sup_inv(1,1) =  H_sup(2,2) / detS; H_sup_inv(1,2) = -H_sup(1,2) / detS
    H_sup_inv(2,1) = -H_sup(2,1) / detS; H_sup_inv(2,2) =  H_sup(1,1) / detS

    icen = 0
    do t1 = 0, Hnf(1,1) - 1
        do t2 = 0, Hnf(2,2) - 1
            do iatm = 1, natm_in
                r2 = (uv_in(1, iatm) + dble(t1)) * L_orig(:,1) + (uv_in(2, iatm) + dble(t2)) * L_orig(:,2)
                uv_new = matmul(H_sup_inv, r2)
                if (irot180 == 1) uv_new = -uv_new
                uv_new(1) = uv_new(1) + du_sh
                uv_new(2) = uv_new(2) + dv_sh
                do k = 1, 2
                    uv_new(k) = uv_new(k) - floor(uv_new(k))
                    if (abs(uv_new(k)) < 1D-10 .or. abs(uv_new(k) - 1D0) < 1D-10) uv_new(k) = 0D0
                end do
                xy_new = matmul(H_target, uv_new)
                icen = icen + 1
                a_tmp_loc(icen) = a_in(iatm)
                a_tmp_loc(icen)%x = xy_new(1)
                a_tmp_loc(icen)%y = xy_new(2)
                a_tmp_loc(icen)%z = z_base_bohr + z_rel_in(iatm)
            end do
        end do
    end do

    !Sort atoms inside this layer from bottom to top (ascending Z, tie-break Y then X)
    do i = 1, n_out
        zord(i) = i
    end do
    do i = 1, n_out - 1
        do j = i + 1, n_out
            if (a_tmp_loc(zord(j))%z < a_tmp_loc(zord(i))%z - 1D-6 .or. &
               (abs(a_tmp_loc(zord(j))%z - a_tmp_loc(zord(i))%z) <= 1D-6 .and. &
                a_tmp_loc(zord(j))%y < a_tmp_loc(zord(i))%y - 1D-6) .or. &
               (abs(a_tmp_loc(zord(j))%z - a_tmp_loc(zord(i))%z) <= 1D-6 .and. &
                abs(a_tmp_loc(zord(j))%y - a_tmp_loc(zord(i))%y) <= 1D-6 .and. &
                a_tmp_loc(zord(j))%x < a_tmp_loc(zord(i))%x - 1D-6)) then
                m = zord(i); zord(i) = zord(j); zord(j) = m
            end if
        end do
    end do
    do i = 1, n_out
        a_out(i) = a_tmp_loc(zord(i))
    end do
    deallocate(a_tmp_loc, zord)
    end subroutine

    !!--- Main interactive driver for Option 33: Build heterostructure from two periodic structures
    subroutine mode_build_hetero(itrans)
    integer, intent(out) :: itrans
    integer, parameter :: max_cand = 2000
    type(atomtype), allocatable :: a_A(:), a_B(:), a_A_sup(:), a_B_sup(:), a_swap(:)
    double precision, allocatable :: uv_A(:,:), z_A(:), uv_B(:,:), z_B(:)
    integer, allocatable :: elem_tmp(:), disp_ord(:)
    integer, allocatable :: c_NA(:), c_NB(:), c_MA(:,:,:), c_MB(:,:,:)
    double precision, allocatable :: c_area(:), c_a(:), c_b(:), c_gam(:), c_twist(:), c_erms(:), c_emax(:)
    double precision, allocatable :: c_eArms(:), c_eAmax(:), c_eBrms(:), c_eBmax(:)
    double precision, allocatable :: c_eA1(:), c_eA2(:), c_eB1(:), c_eB2(:)
    logical, allocatable :: c_pareto(:)
    integer :: n_A, n_B, ifpbc_A, ifpbc_B, iaxis_A, iaxis_B, hint_A, hint_B
    double precision :: cv1_A(3), cv2_A(3), cv3_A(3), cv1_B(3), cv2_B(3), cv3_B(3), vtmp3(3)
    double precision :: L_A(2,2), L_B(2,2), thickA_b, thickB_b, areaA_b2, areaB_b2
    double precision :: aA_A, bA_A, gamA, aB_A, bB_A, gamB, areaA_A2, areaB_A2
    double precision :: max_strain_pct, max_area_A2, gam_lo, gam_hi, twist_tgt, twist_tol
    double precision :: d_inter_A, vac_A, zbot_A, sh_val1, sh_val2, du_use, dv_use
    double precision :: H_supA(2,2), H_supB(2,2), H_com(2,2), H_com_al(2,2), H_fin3(3,3), Rmat(3,3)
    double precision :: H_tmp3(3,3), H_al3(3,3), H_inv2(2,2), detH2, xy_sh(2), uv_sh(2)
    double precision :: z0_bohr, Lc_bohr, a_len, b_len, c_len, alp, bet, gam
    double precision :: dmin2, dminAB2, dmin_A, dminAB_A, dr(3), rtmp1, rtmp2
    double precision :: th_chk, erms_c, emax_c, eArms_c, eAmax_c, eBrms_c, eBmax_c
    double precision :: eA1_c, eA2_c, eB1_c, eB2_c
    integer :: max_atoms, istrain_mode, igam_mode, itwist_mode, ishift_mode, iflip_B, irot180_B, izpos_mode
    integer :: ncand, icapped_mult, isort_mode, ndisp, isel, isel2, ios, ierr, nread, idx_pick, ic, jc, itmp
    integer :: nA_sup, nB_sup, i, j, di, dj, npareto, nshow
    logical :: need_extract_A, need_extract_B, built_done, swap_ij
    character(len=200) :: file_B, line_in
    character(len=64) :: form_A, form_B
    character(len=1) :: axname(3)

    axname = (/ 'a', 'b', 'c' /)
    itrans = 0

    if (ifPBC < 2) then
        write(*,"(a)") " Error: Heterostructure construction requires a 2D or 3D periodic structure to be loaded first!"
        write(*,*) "Press ENTER button to continue"
        read(*,*)
        return
    end if
    call init_PBC

    !Snapshot Part A (current system in memory)
    n_A = ncenter
    allocate(a_A(n_A))
    a_A = a
    ifpbc_A = ifPBC
    cv1_A = cellv1; cv2_A = cellv2; cv3_A = cellv3
    iaxis_A = 3
    iaxis_B = 3
    iflip_B = 0
    irot180_B = 0

    call ht_extract_layer_2d(n_A, a_A, ifpbc_A, cv1_A, cv2_A, cv3_A, iaxis_A, 0, &
                             L_A, uv_A, z_A, thickA_b, areaA_b2, hint_A, ierr)
    if (ierr /= 0) then
        write(*,"(a)") " Error: Current structure has degenerate in-plane cell vectors!"
        deallocate(a_A)
        write(*,*) "Press ENTER button to continue"
        read(*,*)
        return
    end if
    allocate(elem_tmp(n_A))
    elem_tmp = a_A(:)%index
    call slab_format_formula(n_A, elem_tmp, form_A)
    deallocate(elem_tmp)
    aA_A = dsqrt(L_A(1,1)**2 + L_A(2,1)**2) * b2a
    bA_A = dsqrt(L_A(1,2)**2 + L_A(2,2)**2) * b2a
    gamA = ht_vecang_2d(L_A(:,1), L_A(:,2))
    areaA_A2 = areaA_b2 * b2a * b2a
    write(*,"(/,' Part A (current system): ',i0,' atoms (',a,'),  a=',f8.4,' A,  b=',f8.4,' A,  gamma=',&
        &f7.2,' deg,  thick=',f6.2,' A')") n_A, trim(form_A), aA_A, bA_A, gamA, thickA_b * b2a
    if (hint_A > 0) then
        write(*,"(' Hint: Vacuum in Part A appears to lie along axis ',a,' rather than c (adjustable in Option 9).')") axname(hint_A)
    end if

    !Prompt for Part B crystal file
    do while (.true.)
        write(*,"(/,a)") " Input file path of the second periodic structure (Part B, overlayer / top)"
        write(*,"(a)") " (any crystal format supported by Multiwfn, e.g. .cif, POSCAR, .pdb, .gro; ""q"" to cancel):"
        read(*,"(a)") file_B
        line_in = adjustl(file_B)
        if (trim(line_in) == 'q' .or. trim(line_in) == 'Q') then
            deallocate(a_A, uv_A, z_A)
            write(*,*) "Cancelled."
            return
        end if
        call ht_load_second_file(file_B, a_B, n_B, ifpbc_B, cv1_B, cv2_B, cv3_B, ierr)
        if (ierr == 0) then
            call ht_extract_layer_2d(n_B, a_B, ifpbc_B, cv1_B, cv2_B, cv3_B, iaxis_B, iflip_B, &
                                     L_B, uv_B, z_B, thickB_b, areaB_b2, hint_B, ierr)
            if (ierr == 0) exit
            write(*,"(a)") " Error: The second structure has degenerate in-plane cell vectors!"
            if (allocated(a_B)) deallocate(a_B)
        else if (ierr == 1) then
            write(*,"(a)") " Error: File not found! Please check the path and try again."
        else if (ierr == 2) then
            write(*,"(a)") " Error: Could not read atomic coordinates from this file!"
        else if (ierr == 3) then
            write(*,"(a)") " Error: This file does not contain 2D/3D periodic cell information!"
        end if
    end do

    !Default heterostructure settings (zero-config ready)
    max_strain_pct = 3.0D0
    max_atoms = 300
    max_area_A2 = 0D0       !0 = no extra area cap beyond max_atoms
    istrain_mode = 1        !1=Strain B to match A, 2=Strain A to match B, 3=Average
    igam_mode = 1           !1=Any reduced (60-120), 2=Orthogonal (90), 3=Hexagonal (60/120), 4=Custom
    gam_lo = 60D0; gam_hi = 120D0
    itwist_mode = 1         !1=Any twist angle, 2=Target twist +/- tol
    twist_tgt = 0D0; twist_tol = 1.0D0
    d_inter_A = 3.0D0
    vac_A = 15.0D0
    izpos_mode = 1          !1=Centered in c, 2=Bottom atom at zbot_A
    zbot_A = 2.0D0
    ishift_mode = 1         !1=Fractional (du, dv) of final cell, 2=Cartesian (dx, dy) in A
    sh_val1 = 0D0; sh_val2 = 0D0
    isort_mode = 1          !1=RMS strain asc, 2=Atoms asc, 3=Pareto-optimal only

    need_extract_A = .false.
    need_extract_B = .true.
    built_done = .false.

    do while (.not. built_done)
        if (need_extract_A) then
            if (allocated(uv_A)) deallocate(uv_A, z_A)
            call ht_extract_layer_2d(n_A, a_A, ifpbc_A, cv1_A, cv2_A, cv3_A, iaxis_A, 0, &
                                     L_A, uv_A, z_A, thickA_b, areaA_b2, hint_A, ierr)
            need_extract_A = .false.
        end if
        if (need_extract_B) then
            if (allocated(uv_B)) deallocate(uv_B, z_B)
            call ht_extract_layer_2d(n_B, a_B, ifpbc_B, cv1_B, cv2_B, cv3_B, iaxis_B, iflip_B, &
                                     L_B, uv_B, z_B, thickB_b, areaB_b2, hint_B, ierr)
            need_extract_B = .false.
        end if

        allocate(elem_tmp(n_A))
        elem_tmp = a_A(:)%index
        call slab_format_formula(n_A, elem_tmp, form_A)
        deallocate(elem_tmp)
        allocate(elem_tmp(n_B))
        elem_tmp = a_B(:)%index
        call slab_format_formula(n_B, elem_tmp, form_B)
        deallocate(elem_tmp)

        aA_A = dsqrt(L_A(1,1)**2 + L_A(2,1)**2) * b2a
        bA_A = dsqrt(L_A(1,2)**2 + L_A(2,2)**2) * b2a
        gamA = ht_vecang_2d(L_A(:,1), L_A(:,2))
        areaA_A2 = areaA_b2 * b2a * b2a
        aB_A = dsqrt(L_B(1,1)**2 + L_B(2,1)**2) * b2a
        bB_A = dsqrt(L_B(1,2)**2 + L_B(2,2)**2) * b2a
        gamB = ht_vecang_2d(L_B(:,1), L_B(:,2))
        areaB_A2 = areaB_b2 * b2a * b2a

        write(*,*)
        write(*,"(a)") " ================ Build heterostructure (A = bottom, B = top) ================"
        write(*,"(' Part A (bottom): ',i5,' atoms (',a,'),  a=',f7.3,' A, b=',f7.3,' A, gamma=',f6.2,' deg, thick=',f5.2,' A')") &
            n_A, trim(form_A), aA_A, bA_A, gamA, thickA_b * b2a
        write(*,"(' Part B (top):    ',i5,' atoms (',a,'),  a=',f7.3,' A, b=',f7.3,' A, gamma=',f6.2,' deg, thick=',f5.2,' A')") &
            n_B, trim(form_B), aB_A, bB_A, gamB, thickB_b * b2a
        if (hint_B > 0) then
            write(*,"(' Hint: Vacuum in Part B appears to lie along axis ',a,&
                &' rather than c (adjustable in Option 9).')") axname(hint_B)
        end if
        write(*,*)
        write(*,*) "-1 Return without modifying geometry"
        write(*,*) " 0 Start searching for matching heterostructure supercells!"
        write(*,"('  1 Set maximum strain tolerance                Current:',f6.2,' % (max principal strain)')") max_strain_pct
        write(*,"('  2 Set maximum total number of atoms           Current:',i6)") max_atoms
        if (istrain_mode == 1) then
            write(*,"(a)") "  3 Set strain distribution mode                Current: Strain B to match A (fix A as substrate)"
        else if (istrain_mode == 2) then
            write(*,"(a)") "  3 Set strain distribution mode                Current: Strain A to match B (fix B as substrate)"
        else
            write(*,"(a)") "  3 Set strain distribution mode                Current: Average lattice (share strain between A & B)"
        end if
        if (igam_mode == 1) then
            write(*,"(a)") "  4 Set cell angle gamma filter                 Current: Any reduced cell (60 to 120 deg)"
        else if (igam_mode == 2) then
            write(*,"(a)") "  4 Set cell angle gamma filter                 Current: Orthogonal cells only (gamma = 90 deg)"
        else if (igam_mode == 3) then
            write(*,"(a)") "  4 Set cell angle gamma filter                 Current: Hexagonal cells only (gamma = 60/120 deg)"
        else
            write(*,"('  4 Set cell angle gamma filter                 Current:',f6.1,' to',f6.1,' deg')") gam_lo, gam_hi
        end if
        if (itwist_mode == 1) then
            write(*,"(a)") "  5 Set relative twist angle constraint         Current: Any twist angle"
        else
            write(*,"('  5 Set relative twist angle constraint         Current:',f6.2,' +/-',f5.2,' deg')") twist_tgt, twist_tol
        end if
        write(*,"('  6 Set interlayer distance and vacuum          Current: Interlayer=',f6.3,' A,  Vacuum=',f6.2,' A')") &
            d_inter_A, vac_A
        if (ishift_mode == 1) then
            write(*,"('  7 Set lateral shift & overlayer orientation   Current: Frac=(',f5.3,',',f5.3,&
                &'), FlipB=',a3,', Rot180=',a3)") sh_val1, sh_val2, merge("Yes", "No ", iflip_B == 1), &
                merge("Yes", "No ", irot180_B == 1)
        else
            write(*,"('  7 Set lateral shift & overlayer orientation   Current: Cart=(',f5.2,',',f5.2,&
                &')A, FlipB=',a3,', Rot180=',a3)") sh_val1, sh_val2, merge("Yes", "No ", iflip_B == 1), &
                merge("Yes", "No ", irot180_B == 1)
        end if
        write(*,"(a)") "  8 Swap Part A (bottom) and Part B (top)"
        write(*,"('  9 Advanced settings (stacking axes: ',a,'/',a,', Z pos, max area, reload B)')") &
            axname(iaxis_A), axname(iaxis_B)

        read(*,*,iostat=ios) isel
        if (ios /= 0) then
            write(*,*) "Error: Please input a valid integer option!"
            cycle
        end if

        if (isel == -1) then
            write(*,*) "Cancelled."
            exit
        else if (isel == 1) then
            write(*,*) "Input maximum allowed principal strain in % (e.g. 3.0 means <= 3.0%):"
            read(*,*,iostat=ios) rtmp1
            if (ios == 0 .and. rtmp1 > 0D0 .and. rtmp1 <= 40D0) then
                max_strain_pct = rtmp1
            else
                write(*,*) "Error: Please input a value between 0 and 40 (%)!"
            end if
        else if (isel == 2) then
            write(*,"(' Input maximum total number of atoms (integer >= ',i0,', e.g. 300):')") n_A + n_B
            read(*,*,iostat=ios) isel2
            if (ios == 0 .and. isel2 >= n_A + n_B) then
                max_atoms = isel2
            else
                write(*,*) "Error: Must be at least n_A + n_B!"
            end if
        else if (isel == 3) then
            write(*,*) "Choose how lattice mismatch strain is distributed:"
            write(*,*) "1 Strain Part B (top) to match Part A (bottom)  [fix A as substrate]"
            write(*,*) "2 Strain Part A (bottom) to match Part B (top)  [fix B as substrate]"
            write(*,*) "3 Average lattice (share strain equally between Part A and Part B)"
            read(*,*,iostat=ios) isel2
            if (ios == 0 .and. isel2 >= 1 .and. isel2 <= 3) istrain_mode = isel2
        else if (isel == 4) then
            write(*,*) "Choose allowed surface cell angle gamma:"
            write(*,*) "1 Any reduced cell (60 to 120 deg, default)"
            write(*,*) "2 Orthogonal (rectangular) cells only (gamma = 90 deg)"
            write(*,*) "3 Hexagonal cells only (gamma = 60 or 120 deg)"
            write(*,*) "4 Custom angle range [min, max] in degrees"
            read(*,*,iostat=ios) isel2
            if (ios /= 0) cycle
            if (isel2 >= 1 .and. isel2 <= 3) then
                igam_mode = isel2
            else if (isel2 == 4) then
                write(*,*) "Input gamma_min, gamma_max in degrees (e.g. 80, 100):"
                read(*,"(a)") line_in
                call slab_parse_1or2_real(line_in, rtmp1, rtmp2, nread, ierr)
                if (ierr == 0 .and. nread == 2 .and. rtmp1 > 0D0 .and. rtmp2 > rtmp1 .and. rtmp2 < 180D0) then
                    igam_mode = 4; gam_lo = rtmp1; gam_hi = rtmp2
                else
                    write(*,*) "Error: Invalid angle range!"
                end if
            end if
        else if (isel == 5) then
            write(*,*) "Choose relative twist angle constraint:"
            write(*,*) "1 Any twist angle (automatically discovers all commensurate orientations)"
            write(*,*) "2 Target twist angle theta +/- tolerance (in degrees)"
            read(*,*,iostat=ios) isel2
            if (ios /= 0) cycle
            if (isel2 == 1) then
                itwist_mode = 1
            else if (isel2 == 2) then
                write(*,*) "Input target twist angle and tolerance in degrees (e.g. 0, 1.0 or 30, 0.5):"
                read(*,"(a)") line_in
                call slab_parse_1or2_real(line_in, rtmp1, rtmp2, nread, ierr)
                if (ierr == 0 .and. nread == 2 .and. rtmp2 >= 0D0) then
                    itwist_mode = 2; twist_tgt = rtmp1; twist_tol = rtmp2
                else
                    write(*,*) "Error: Please input two numbers (target_deg, tol_deg >= 0)!"
                end if
            end if
        else if (isel == 6) then
            write(*,"(' Input interlayer distance (A) and vacuum thickness (A), e.g. 3.0, 15.0 (current:',f6.3,',',f6.2,'):')") &
                d_inter_A, vac_A
            read(*,"(a)") line_in
            call slab_parse_1or2_real(line_in, rtmp1, rtmp2, nread, ierr)
            if (ierr == 0 .and. nread == 2 .and. rtmp1 > 0D0 .and. rtmp2 >= 0D0) then
                d_inter_A = rtmp1; vac_A = rtmp2
            else
                write(*,*) "Error: Please input two numbers: interlayer (>0) and vacuum (>=0)!"
            end if
        else if (isel == 7) then
            write(*,*) "Lateral shift and overlayer (Part B) orientation:"
            write(*,*) "1 Set fractional lateral shift (du, dv) of Part B in final supercell"
            write(*,*) "2 Set Cartesian lateral shift (dx, dy) of Part B in Angstrom"
            write(*,"(' 3 Toggle flipping Part B upside down (180 deg around X)   Current: ',a)") merge("Yes", "No ", iflip_B == 1)
            write(*,"(' 4 Toggle rotating Part B by 180 deg in-plane              Current: ',a)") merge("Yes", "No ", irot180_B == 1)
            read(*,*,iostat=ios) isel2
            if (ios /= 0) cycle
            if (isel2 == 1) then
                write(*,*) "Input fractional shift du, dv (e.g. 0.3333, 0.6667 or 0.5, 0.5):"
                read(*,"(a)") line_in
                call slab_parse_1or2_real(line_in, rtmp1, rtmp2, nread, ierr)
                if (ierr == 0 .and. nread == 2) then
                    ishift_mode = 1; sh_val1 = rtmp1; sh_val2 = rtmp2
                end if
            else if (isel2 == 2) then
                write(*,*) "Input Cartesian shift dx, dy in Angstrom (e.g. 1.2, 0.5):"
                read(*,"(a)") line_in
                call slab_parse_1or2_real(line_in, rtmp1, rtmp2, nread, ierr)
                if (ierr == 0 .and. nread == 2) then
                    ishift_mode = 2; sh_val1 = rtmp1; sh_val2 = rtmp2
                end if
            else if (isel2 == 3) then
                iflip_B = 1 - iflip_B
                need_extract_B = .true.
            else if (isel2 == 4) then
                irot180_B = 1 - irot180_B
            end if
        else if (isel == 8) then
            !Swap Part A and Part B completely
            allocate(a_swap(n_A)); a_swap = a_A
            deallocate(a_A); allocate(a_A(n_B)); a_A = a_B
            deallocate(a_B); allocate(a_B(n_A)); a_B = a_swap
            deallocate(a_swap)
            itmp = n_A; n_A = n_B; n_B = itmp
            itmp = ifpbc_A; ifpbc_A = ifpbc_B; ifpbc_B = itmp
            itmp = iaxis_A; iaxis_A = iaxis_B; iaxis_B = itmp
            vtmp3 = cv1_A; cv1_A = cv1_B; cv1_B = vtmp3
            vtmp3 = cv2_A; cv2_A = cv2_B; cv2_B = vtmp3
            vtmp3 = cv3_A; cv3_A = cv3_B; cv3_B = vtmp3
            iflip_B = 0; irot180_B = 0
            need_extract_A = .true.; need_extract_B = .true.
            write(*,*) "Part A (bottom) and Part B (top) have been swapped."
        else if (isel == 9) then
            write(*,*) "Advanced settings:"
            write(*,"(' 1 Set stacking axis of Part A (1=a, 2=b, 3=c)     Current: ',a)") axname(iaxis_A)
            write(*,"(' 2 Set stacking axis of Part B (1=a, 2=b, 3=c)     Current: ',a)") axname(iaxis_B)
            if (izpos_mode == 1) then
                write(*,"(a)") " 3 Set slab Z positioning                          Current: Centered in c"
            else
                write(*,"(' 3 Set slab Z positioning                          Current: Bottom at Z=',f6.2,' A')") zbot_A
            end if
            if (max_area_A2 > 1D-6) then
                write(*,"(' 4 Set maximum interface area cap (0=unlimited)    Current:',f9.2,' A^2')") max_area_A2
            else
                write(*,"(a)") " 4 Set maximum interface area cap (0=unlimited)    Current: Unlimited"
            end if
            write(*,"(a)") " 5 Reload Part B from another crystal file"
            read(*,*,iostat=ios) isel2
            if (ios /= 0) cycle
            if (isel2 == 1) then
                if (ifpbc_A == 2) then
                    write(*,*) "Note: Part A is a 2D periodic system (stacking normal is fixed perpendicular to ab)."
                else
                    write(*,*) "Input stacking axis for Part A (1=a, 2=b, 3=c):"
                    read(*,*,iostat=ios) i
                    if (ios == 0 .and. i >= 1 .and. i <= 3) then
                        iaxis_A = i; need_extract_A = .true.
                    end if
                end if
            else if (isel2 == 2) then
                if (ifpbc_B == 2) then
                    write(*,*) "Note: Part B is a 2D periodic system (stacking normal is fixed perpendicular to ab)."
                else
                    write(*,*) "Input stacking axis for Part B (1=a, 2=b, 3=c):"
                    read(*,*,iostat=ios) i
                    if (ios == 0 .and. i >= 1 .and. i <= 3) then
                        iaxis_B = i; need_extract_B = .true.
                    end if
                end if
            else if (isel2 == 3) then
                write(*,*) "1 Centered in c-axis (equal vacuum on bottom and top)"
                write(*,*) "2 Place bottom atom at a specified Z coordinate (in Angstrom)"
                read(*,*,iostat=ios) i
                if (ios == 0 .and. i == 1) then
                    izpos_mode = 1
                else if (ios == 0 .and. i == 2) then
                    write(*,*) "Input bottom atom Z coordinate in Angstrom (>= 0, e.g. 2.0):"
                    read(*,*,iostat=ios) rtmp1
                    if (ios == 0 .and. rtmp1 >= 0D0) then
                        izpos_mode = 2; zbot_A = rtmp1
                    end if
                end if
            else if (isel2 == 4) then
                write(*,*) "Input maximum interface area in Angstrom^2 (0 for unlimited):"
                read(*,*,iostat=ios) rtmp1
                if (ios == 0 .and. rtmp1 >= 0D0) max_area_A2 = rtmp1
            else if (isel2 == 5) then
                write(*,*) "Input new file path for Part B:"
                read(*,"(a)") file_B
                block
                    type(atomtype), allocatable :: a_newB(:)
                    integer :: n_newB, pbc_newB
                    double precision :: c1n(3), c2n(3), c3n(3)
                    call ht_load_second_file(file_B, a_newB, n_newB, pbc_newB, c1n, c2n, c3n, ierr)
                    if (ierr == 0) then
                        deallocate(a_B); allocate(a_B(n_newB)); a_B = a_newB
                        deallocate(a_newB)
                        n_B = n_newB; ifpbc_B = pbc_newB
                        cv1_B = c1n; cv2_B = c2n; cv3_B = c3n
                        iaxis_B = 3; iflip_B = 0; irot180_B = 0
                        need_extract_B = .true.
                        write(*,*) "Part B reloaded successfully."
                    else
                        write(*,*) "Error: Failed to load the specified periodic file! Keeping previous Part B."
                    end if
                end block
            end if
        else if (isel == 0) then
            if (.not. allocated(c_NA)) then
                allocate(c_NA(max_cand), c_NB(max_cand), c_MA(2,2,max_cand), c_MB(2,2,max_cand))
                allocate(c_area(max_cand), c_a(max_cand), c_b(max_cand), c_gam(max_cand))
                allocate(c_twist(max_cand), c_erms(max_cand), c_emax(max_cand))
                allocate(c_eArms(max_cand), c_eAmax(max_cand), c_eBrms(max_cand), c_eBmax(max_cand))
                allocate(c_eA1(max_cand), c_eA2(max_cand), c_eB1(max_cand), c_eB2(max_cand), c_pareto(max_cand))
            end if
            !Run fast Zur-McGill 2D lattice matching search
            write(*,"(/,a)") " Searching for matching heterostructure supercells..."
            call ht_search_matches(L_A, L_B, n_A, n_B, areaA_A2, areaB_A2, &
                                   max_strain_pct / 100D0, max_atoms, max_area_A2, istrain_mode, &
                                   igam_mode, gam_lo, gam_hi, itwist_mode, twist_tgt, twist_tol, &
                                   max_cand, ncand, c_NA, c_NB, c_MA, c_MB, c_area, c_a, c_b, c_gam, &
                                   c_twist, c_erms, c_emax, c_eArms, c_eAmax, c_eBrms, c_eBmax, &
                                   c_eA1, c_eA2, c_eB1, c_eB2, c_pareto, icapped_mult)

            if (icapped_mult == 1) then
                write(*,"(a)") " Note: Search multiplier was capped at 200 per component for efficiency."
            end if
            if (ncand == 0) then
                write(*,"(/,a)") " No matching supercell found within the current strain / atom-count / angle criteria."
                write(*,"(a)") " Tip: Try increasing maximum strain tolerance (Option 1), increasing max atoms (Option 2),"
                write(*,"(a)") "      using average lattice strain (Option 3 -> 3), or relaxing angle filters (Options 4/5)."
                cycle
            end if

            !Interactive candidate browser & builder loop (no need to re-search when adjusting stacking!)
            if (allocated(disp_ord)) deallocate(disp_ord)
            allocate(disp_ord(ncand))
            npareto = count(c_pareto(1:ncand))
            nshow = 30

            do while (.true.)
                !Build display order: 1=Pareto-first, 2=RMS strain asc, 3=Atoms asc, 4=Pareto-only
                ndisp = 0
                do ic = 1, ncand
                    if (isort_mode == 4 .and. .not. c_pareto(ic)) cycle
                    ndisp = ndisp + 1
                    disp_ord(ndisp) = ic
                end do
                do i = 1, ndisp - 1
                    do j = i + 1, ndisp
                        ic = disp_ord(i); jc = disp_ord(j)
                        swap_ij = .false.
                        if (isort_mode == 1) then
                            if (c_pareto(jc) .and. .not. c_pareto(ic)) then
                                swap_ij = .true.
                            else if (c_pareto(jc) .and. c_pareto(ic)) then
                                if (c_NA(jc)*n_A + c_NB(jc)*n_B < c_NA(ic)*n_A + c_NB(ic)*n_B) swap_ij = .true.
                            else if (.not. c_pareto(jc) .and. .not. c_pareto(ic)) then
                                if (c_erms(jc) < c_erms(ic) - 1D-6 .or. &
                                   (abs(c_erms(jc) - c_erms(ic)) <= 1D-6 .and. &
                                    c_NA(jc)*n_A + c_NB(jc)*n_B < c_NA(ic)*n_A + c_NB(ic)*n_B)) swap_ij = .true.
                            end if
                        else if (isort_mode == 2) then
                            if (c_erms(jc) < c_erms(ic) - 1D-6 .or. &
                               (abs(c_erms(jc) - c_erms(ic)) <= 1D-6 .and. &
                                c_NA(jc)*n_A + c_NB(jc)*n_B < c_NA(ic)*n_A + c_NB(ic)*n_B)) swap_ij = .true.
                        else
                            if (c_NA(jc)*n_A + c_NB(jc)*n_B < c_NA(ic)*n_A + c_NB(ic)*n_B .or. &
                               (c_NA(jc)*n_A + c_NB(jc)*n_B == c_NA(ic)*n_A + c_NB(ic)*n_B .and. &
                                c_erms(jc) < c_erms(ic) - 1D-6)) swap_ij = .true.
                        end if
                        if (swap_ij) then
                            disp_ord(i) = jc; disp_ord(j) = ic
                        end if
                    end do
                end do

                write(*,*)
                if (isort_mode == 1) then
                    write(*,"(' Found ',i0,' unique match(es) (',i0,' Pareto-optimal * shown first, then lowest strain):')") &
                        ncand, npareto
                else if (isort_mode == 2) then
                    write(*,"(' Found ',i0,' unique match(es) (',i0,' Pareto-optimal marked *), sorted by RMS strain:')") &
                        ncand, npareto
                else if (isort_mode == 3) then
                    write(*,"(' Found ',i0,' unique match(es) (',i0,' Pareto-optimal marked *), sorted by total atoms:')") &
                        ncand, npareto
                else
                    write(*,"(' Showing ',i0,' Pareto-optimal trade-off match(es) (out of ',i0,' total), sorted by atoms:')") &
                        ndisp, ncand
                end if
                write(*,"(a)") " Idx Atoms (   A+   B)  Mul(A,B)   Area  a(A)  b(A)  gamma  Twist   RMS%   Max%"
                do i = 1, min(ndisp, nshow)
                    ic = disp_ord(i)
                    write(*,"(i4,a1,i5,' (',i4,'+',i4,') (',i3,',',i3,')',f7.1,2f6.2,2f7.2,2f7.3)") &
                        i, merge('*', ' ', c_pareto(ic)), c_NA(ic)*n_A + c_NB(ic)*n_B, &
                        c_NA(ic)*n_A, c_NB(ic)*n_B, c_NA(ic), c_NB(ic), &
                        c_area(ic), c_a(ic), c_b(ic), c_gam(ic), c_twist(ic), &
                        c_erms(ic)*100D0, c_emax(ic)*100D0
                end do
                if (ndisp > nshow) then
                    write(*,"(' ... showing top ',i0,' of ',i0,' matches (input -5 to show all)')") nshow, ndisp
                end if

                write(*,*)
                write(*,"(' Input candidate index (1 to ',i0,') to build that heterostructure, or:')") ndisp
                write(*,"(a)") "  -1 Return to search settings menu"
                write(*,"(a)") "  -2 Switch sort/view mode (Pareto-first / Strain / Atoms / Pareto-only)"
                write(*,"(a)") "  -3 Inspect detailed matrices & strains of a candidate"
                write(*,"(a)") "  -4 Adjust stacking (interlayer dist, vacuum, lateral shift, Rot180)"
                if (ndisp > nshow) write(*,"(a)") "  -5 Show all listed candidates"
                read(*,*,iostat=ios) idx_pick
                if (ios /= 0) then
                    write(*,*) "Error: Please input a valid integer!"
                    cycle
                end if

                if (idx_pick == -1) then
                    exit
                else if (idx_pick == -2) then
                    write(*,*) "1 Show Pareto-optimal matches first, then lowest RMS strain (recommended)"
                    write(*,*) "2 Sort all matches by RMS strain (ascending)"
                    write(*,*) "3 Sort all matches by total atom count (ascending)"
                    write(*,*) "4 Show Pareto-optimal matches only (best atom-count vs strain trade-offs)"
                    read(*,*,iostat=ios) isel2
                    if (ios == 0 .and. isel2 >= 1 .and. isel2 <= 4) isort_mode = isel2
                else if (idx_pick == -5) then
                    nshow = ndisp
                else if (idx_pick == -3) then
                    write(*,"(' Input candidate index (1 to ',i0,') to inspect:')") ndisp
                    read(*,*,iostat=ios) isel2
                    if (ios == 0 .and. isel2 >= 1 .and. isel2 <= ndisp) then
                        ic = disp_ord(isel2)
                        write(*,*)
                        write(*,"(' --- Candidate #',i0,' Details ---')") isel2
                        write(*,"(' Total atoms:',i6,'  (Part A:',i5,', Part B:',i5,')   Multipliers: N_A=',i0,', N_B=',i0)") &
                            c_NA(ic)*n_A + c_NB(ic)*n_B, c_NA(ic)*n_A, c_NB(ic)*n_B, c_NA(ic), c_NB(ic)
                        write(*,"(' Cell: a=',f9.4,' A,  b=',f9.4,' A,  gamma=',f8.3,' deg,  Area=',f10.3,' A^2')") &
                            c_a(ic), c_b(ic), c_gam(ic), c_area(ic)
                        write(*,"(' Relative twist angle (B relative to A):',f9.3,' deg')") c_twist(ic)
                        write(*,"(' Part A strain: RMS=',f7.3,'%, Max=',f7.3,'%, Principal=(',sp,f7.3,'%, ',f7.3,'%)',ss)") &
                            c_eArms(ic)*100D0, c_eAmax(ic)*100D0, c_eA1(ic)*100D0, c_eA2(ic)*100D0
                        write(*,"(' Part B strain: RMS=',f7.3,'%, Max=',f7.3,'%, Principal=(',sp,f7.3,'%, ',f7.3,'%)',ss)") &
                            c_eBrms(ic)*100D0, c_eBmax(ic)*100D0, c_eB1(ic)*100D0, c_eB2(ic)*100D0
                        write(*,*) "Transformation matrix M_A (row-wise: a'=M11*a+M12*b, b'=M21*a+M22*b):"
                        write(*,"(4x,2i6)") c_MA(1,1,ic), c_MA(1,2,ic)
                        write(*,"(4x,2i6)") c_MA(2,1,ic), c_MA(2,2,ic)
                        write(*,*) "Transformation matrix M_B (row-wise: a'=M11*a+M12*b, b'=M21*a+M22*b):"
                        write(*,"(4x,2i6)") c_MB(1,1,ic), c_MB(1,2,ic)
                        write(*,"(4x,2i6)") c_MB(2,1,ic), c_MB(2,2,ic)
                    end if
                else if (idx_pick == -4) then
                    write(*,"(' Current: Interlayer=',f6.3,' A, Vacuum=',f6.2,' A, Shift=(',f5.3,',',f5.3,'), Rot180=',a)") &
                        d_inter_A, vac_A, sh_val1, sh_val2, merge("Yes", "No ", irot180_B == 1)
                    write(*,*) "1 Set interlayer distance and vacuum (A)"
                    write(*,*) "2 Set fractional lateral shift (du, dv)"
                    write(*,*) "3 Set Cartesian lateral shift (dx, dy) in Angstrom"
                    write(*,*) "4 Toggle rotating Part B by 180 deg in-plane"
                    read(*,*,iostat=ios) isel2
                    if (ios /= 0) cycle
                    if (isel2 == 1) then
                        write(*,*) "Input interlayer distance (A) and vacuum thickness (A), e.g. 3.2, 15.0:"
                        read(*,"(a)") line_in
                        call slab_parse_1or2_real(line_in, rtmp1, rtmp2, nread, ierr)
                        if (ierr == 0 .and. nread == 2 .and. rtmp1 > 0D0 .and. rtmp2 >= 0D0) then
                            d_inter_A = rtmp1; vac_A = rtmp2
                        end if
                    else if (isel2 == 2) then
                        write(*,*) "Input fractional shift du, dv:"
                        read(*,"(a)") line_in
                        call slab_parse_1or2_real(line_in, rtmp1, rtmp2, nread, ierr)
                        if (ierr == 0 .and. nread == 2) then
                            ishift_mode = 1; sh_val1 = rtmp1; sh_val2 = rtmp2
                        end if
                    else if (isel2 == 3) then
                        write(*,*) "Input Cartesian shift dx, dy in Angstrom:"
                        read(*,"(a)") line_in
                        call slab_parse_1or2_real(line_in, rtmp1, rtmp2, nread, ierr)
                        if (ierr == 0 .and. nread == 2) then
                            ishift_mode = 2; sh_val1 = rtmp1; sh_val2 = rtmp2
                        end if
                    else if (isel2 == 4) then
                        irot180_B = 1 - irot180_B
                    end if
                else if (idx_pick >= 1 .and. idx_pick <= ndisp) then
                    !Build selected heterostructure candidate!
                    ic = disp_ord(idx_pick)
                    H_supA = matmul(L_A, dble(transpose(c_MA(:,:,ic))))
                    H_supB = matmul(L_B, dble(transpose(c_MB(:,:,ic))))
                    call ht_polar_match(H_supA, H_supB, istrain_mode, H_com, th_chk, &
                                        erms_c, emax_c, eArms_c, eAmax_c, eBrms_c, eBmax_c, &
                                        eA1_c, eA2_c, eB1_c, eB2_c)

                    !Align common 2D lattice rigidly so a' -> +X and b' in XY (b'_y > 0)
                    H_tmp3 = 0D0
                    H_tmp3(1:2, 1:2) = H_com
                    H_tmp3(3, 3) = 1D0
                    call ct_align_rotmat(H_tmp3, Rmat, H_al3)
                    H_com_al = H_al3(1:2, 1:2)

                    !Convert lateral shift to fractional coordinates of aligned common supercell
                    if (ishift_mode == 1) then
                        du_use = sh_val1; dv_use = sh_val2
                    else
                        detH2 = H_com_al(1,1)*H_com_al(2,2) - H_com_al(1,2)*H_com_al(2,1)
                        H_inv2(1,1) =  H_com_al(2,2) / detH2; H_inv2(1,2) = -H_com_al(1,2) / detH2
                        H_inv2(2,1) = -H_com_al(2,1) / detH2; H_inv2(2,2) =  H_com_al(1,1) / detH2
                        xy_sh = (/ sh_val1 / b2a, sh_val2 / b2a /)
                        uv_sh = matmul(H_inv2, xy_sh)
                        du_use = uv_sh(1); dv_use = uv_sh(2)
                    end if

                    Lc_bohr = thickA_b + d_inter_A / b2a + thickB_b + vac_A / b2a
                    if (izpos_mode == 1) then
                        z0_bohr = 0.5D0 * (vac_A / b2a)
                    else
                        z0_bohr = min(zbot_A, vac_A) / b2a
                    end if

                    call ht_populate_2d_layer(L_A, c_MA(:,:,ic), H_com_al, n_A, a_A, uv_A, z_A, &
                                              0, 0D0, 0D0, z0_bohr, a_A_sup, nA_sup)
                    call ht_populate_2d_layer(L_B, c_MB(:,:,ic), H_com_al, n_B, a_B, uv_B, z_B, &
                                              irot180_B, du_use, dv_use, z0_bohr + thickA_b + d_inter_A / b2a, &
                                              a_B_sup, nB_sup)

                    !Commit heterostructure to Multiwfn globals (always 3D cell with orthogonal c along +Z)
                    H_fin3 = 0D0
                    H_fin3(1:2, 1:2) = H_com_al
                    H_fin3(3, 3) = Lc_bohr
                    ifPBC = 3
                    if (allocated(a)) deallocate(a)
                    ncenter = nA_sup + nB_sup
                    allocate(a(ncenter))
                    a(1:nA_sup) = a_A_sup(1:nA_sup)
                    a(nA_sup+1:ncenter) = a_B_sup(1:nB_sup)
                    deallocate(a_A_sup, a_B_sup)
                    call ct_update_pbc_globals(H_fin3, 1D0)
                    call guessnelec

                    !Compute minimum overall NN distance & minimum A-B interfacial distance
                    dmin_A = -1D0; dminAB_A = -1D0
                    if (ncenter >= 2 .and. ncenter <= 3000) then
                        dmin2 = 1D30; dminAB2 = 1D30
                        do i = 1, ncenter
                            do j = i, ncenter
                                do di = -1, 1
                                    do dj = -1, 1
                                        if (i == j .and. di == 0 .and. dj == 0) cycle
                                        dr(1) = a(j)%x - a(i)%x + dble(di)*H_fin3(1,1) + dble(dj)*H_fin3(1,2)
                                        dr(2) = a(j)%y - a(i)%y + dble(di)*H_fin3(2,1) + dble(dj)*H_fin3(2,2)
                                        dr(3) = a(j)%z - a(i)%z
                                        rtmp1 = dr(1)*dr(1) + dr(2)*dr(2) + dr(3)*dr(3)
                                        if (rtmp1 < dmin2) dmin2 = rtmp1
                                        if (i <= nA_sup .and. j > nA_sup .and. rtmp1 < dminAB2) dminAB2 = rtmp1
                                    end do
                                end do
                            end do
                        end do
                        if (dmin2 < 1D29) dmin_A = dsqrt(dmin2) * b2a
                        if (dminAB2 < 1D29) dminAB_A = dsqrt(dminAB2) * b2a
                    end if

                    !Print complete heterostructure build summary
                    write(*,*)
                    write(*,"(a)") " Heterostructure construction completed!"
                    write(*,"(' Total atoms:',i6,'   Part A (bottom): atoms 1 - ',i0,' (',i0,' atoms, x',i0,')')") &
                        ncenter, nA_sup, nA_sup, c_NA(ic)
                    write(*,"('                     Part B (top):    atoms ',i0,' - ',i0,' (',i0,' atoms, x',i0,')')") &
                        nA_sup + 1, ncenter, nB_sup, c_NB(ic)
                    write(*,"(' Relative twist angle (B vs A):',f8.3,' deg   Surface area:',f10.3,' A^2')") &
                        c_twist(ic), c_area(ic)
                    write(*,"(' Part A strain: RMS=',f6.3,'%, Max=',f6.3,'%, Principal=(',sp,f6.3,'%, ',f6.3,'%)',ss)") &
                        eArms_c*100D0, eAmax_c*100D0, eA1_c*100D0, eA2_c*100D0
                    write(*,"(' Part B strain: RMS=',f6.3,'%, Max=',f6.3,'%, Principal=(',sp,f6.3,'%, ',f6.3,'%)',ss)") &
                        eBrms_c*100D0, eBmax_c*100D0, eB1_c*100D0, eB2_c*100D0
                    write(*,"(a)") " Transformation matrix M_A (row-wise: a'=M11*a_A+M12*b_A, b'=M21*a_A+M22*b_A):"
                    write(*,"(4x,2i6)") c_MA(1,1,ic), c_MA(1,2,ic)
                    write(*,"(4x,2i6)") c_MA(2,1,ic), c_MA(2,2,ic)
                    write(*,"(a)") " Transformation matrix M_B (row-wise: a'=M11*a_B+M12*b_B, b'=M21*a_B+M22*b_B):"
                    write(*,"(4x,2i6)") c_MB(1,1,ic), c_MB(1,2,ic)
                    write(*,"(4x,2i6)") c_MB(2,1,ic), c_MB(2,2,ic)
                    write(*,"(' Slab thicknesses: Part A=',f7.3,' A, Part B=',f7.3,' A, Interlayer=',&
                        &f6.3,' A, Vacuum=',f6.2,' A')") thickA_b*b2a, thickB_b*b2a, d_inter_A, vac_A
                    if (dmin_A > 0D0) then
                        write(*,"(' Min nearest-neighbor distance:',f8.4,' A   (Min A-B interfacial distance:',f8.4,' A)')") &
                            dmin_A, dminAB_A
                        if (dmin_A < 0.7D0) write(*,"(a)") " Warning: Very short interatomic distance detected!"
                    end if
                    write(*,*) "New cell vectors (in Angstrom):"
                    write(*,"('   Cell vector 1:',3f11.5,'   Norm:',f11.5)") cellv1*b2a, dsqrt(sum(cellv1**2))*b2a
                    write(*,"('   Cell vector 2:',3f11.5,'   Norm:',f11.5)") cellv2*b2a, dsqrt(sum(cellv2**2))*b2a
                    write(*,"('   Cell vector 3:',3f11.5,'   Norm:',f11.5)") cellv3*b2a, dsqrt(sum(cellv3**2))*b2a
                    call getcellabc(a_len, b_len, c_len, alp, bet, gam)
                    write(*,"(' New cell angles:  Alpha=',f9.4,'  Beta=',f9.4,'  Gamma=',f9.4,' degree')") alp, bet, gam
                    itrans = 1
                    built_done = .true.
                    exit
                else
                    write(*,*) "Error: Candidate index out of range!"
                end if
            end do
        end if
    end do

    if (allocated(a_A)) deallocate(a_A)
    if (allocated(a_B)) deallocate(a_B)
    if (allocated(uv_A)) deallocate(uv_A, z_A)
    if (allocated(uv_B)) deallocate(uv_B, z_B)
    if (allocated(disp_ord)) deallocate(disp_ord)
    if (allocated(c_NA)) deallocate(c_NA, c_NB, c_MA, c_MB, c_area, c_a, c_b, c_gam, c_twist, c_erms, c_emax, &
                                    c_eArms, c_eAmax, c_eBrms, c_eBmax, c_eA1, c_eA2, c_eB1, c_eB2, c_pareto)
    end subroutine

end subroutine
