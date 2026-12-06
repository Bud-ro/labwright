with Lw.Heap_Ids; use Lw.Heap_Ids;

package Lw.Class_Roles with
  Pure,
  Always_Terminates
is

   function Role_Of (Kind : Heap_Kind; Code : U16) return Role;

end Lw.Class_Roles;
