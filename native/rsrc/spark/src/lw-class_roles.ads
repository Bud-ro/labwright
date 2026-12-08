with Lw.Heap_Ids;   use Lw.Heap_Ids;
with Lw.Table_Rows; use Lw.Table_Rows;

package Lw.Class_Roles with
  Pure,
  Always_Terminates
is

   function Role_Of (Classes : Class_Row_Array; Kind : Heap_Kind; Code : U16) return Role with
     Pre => Classes'First = 0;

end Lw.Class_Roles;
