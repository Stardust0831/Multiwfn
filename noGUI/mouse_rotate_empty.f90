module mouse_rotate_mod
	implicit none
	contains
	subroutine bind_mouse_rotate(id)
		integer, intent (in) :: id
	end subroutine
	subroutine mouse_rotate(id)
		integer, intent (in) :: id
	end subroutine
end module
