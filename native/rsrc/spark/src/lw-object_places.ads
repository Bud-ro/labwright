with Lw.Heap_Ids;    use Lw.Heap_Ids;
with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Object_Work; use Lw.Object_Work;

package Lw.Object_Places with
  Pure,
  Always_Terminates
is

   function Span_Ok (Objects : Object_Row_Array; Work : Work_Array; First : Big; Stop : Big) return Boolean is
     (Objects'First = 0 and then Work'First = 0 and then Work'Length = Objects'Length and then First >= 0
      and then First <= Stop and then Stop <= Objects'Length);

   function Child_Stop (Objects : Object_Row_Array; R : Big; Stop : Big) return Big is
     (Big'Min (Big (Objects (R).End_Of), Stop))
   with Pre => Objects'First = 0 and then R in 0 .. Objects'Length - 1 and then Stop <= Objects'Length;

   function Next_Sibling (Objects : Object_Row_Array; C : Big) return Big is
     (Big'Max (Big (Objects (C).End_Of), C + 1))
   with Pre => Objects'First = 0 and then C in 0 .. Objects'Length - 1;

   function Parent_In (Objects : Object_Row_Array; R : Big; First : Big) return Big is
     (if Objects (R).Parent /= None and then Big (Objects (R).Parent) in First .. R - 1
      then Big (Objects (R).Parent)
      else -1)
   with Pre => Objects'First = 0 and then R in 0 .. Objects'Length - 1,
     Post => Parent_In'Result = -1 or else Parent_In'Result in First .. R - 1;

   procedure Correct
     (Objects : Object_Row_Array; Work : in out Work_Array; First : Big; Stop : Big; Kind : Heap_Kind)
   with
     Pre => Span_Ok (Objects, Work, First, Stop);

end Lw.Object_Places;
