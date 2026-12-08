with Lw.Heap_Ids;       use Lw.Heap_Ids;
with Lw.Table_Rows;     use Lw.Table_Rows;
with Lw.Object_Work;    use Lw.Object_Work;
with Lw.Object_Places;  use Lw.Object_Places;

package Lw.Object_Roles with
  Pure,
  Always_Terminates
is

   procedure Assign_Roles
     (Objects : in out Object_Row_Array; Work : Work_Array; Classes : Class_Row_Array; First : Big; Stop : Big;
      Kind    : Heap_Kind)
   with
     Pre => Span_Ok (Objects, Work, First, Stop) and then Classes'First = 0;

   procedure Bubble_Labels
     (Objects : in out Object_Row_Array; Work : Work_Array; Pool : Byte_Array; First : Big; Stop : Big)
   with
     Pre => Span_Ok (Objects, Work, First, Stop) and then Pool'First = 0;

end Lw.Object_Roles;
