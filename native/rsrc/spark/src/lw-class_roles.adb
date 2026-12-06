with Lw.Catalogue_Data; use Lw.Catalogue_Data;

package body Lw.Class_Roles is

   function Role_Of (Kind : Heap_Kind; Code : U16) return Role is
   begin
      for C of Class_Rows loop
         if C.Code = Code and then C.Heap = U16 (Heap_Kind'Pos (Kind)) then
            return (if C.Role <= Role'Pos (Role'Last) then Role'Val (C.Role) else Unknown_Role);
         end if;
      end loop;
      return Unknown_Role;
   end Role_Of;

end Lw.Class_Roles;
