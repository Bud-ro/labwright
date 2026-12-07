with Lw.Rows;       use Lw.Rows;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Graph_Work; use Lw.Graph_Work;
with Lw.Graph_Ids;  use Lw.Graph_Ids;

package Lw.Graph_Query with
  Pure,
  Always_Terminates
is

   No_Row : constant := -1;

   subtype Maybe_Row is Big range No_Row .. Index'Last;

   function Has_Row (Objects : Object_Row_Array; R : Big) return Boolean is
     (Objects'First = 0 and then R in 0 .. Objects'Length - 1);

   function Row_Value (Raw : U32) return Maybe_Row is (if Raw = None then No_Row else Big (Raw));

   function Raw_Row (R : Maybe_Row) return U32 is (if R = No_Row then None else U32 (R));

   function Bounded_End (Stop : Length; R : Index; Count : Length) return Big is
     (if Stop > R and then Stop <= Count then Stop else R + 1)
   with
     Pre  => R < Count,
     Post => Bounded_End'Result > R and then Bounded_End'Result <= Count;

   function Child_End (Objects : Object_Row_Array; R : Big) return Big is
     (Bounded_End (Big (Objects (R).End_Of), R, Objects'Length))
   with
     Pre  => Has_Row (Objects, R),
     Post => Child_End'Result > R and then Child_End'Result <= Objects'Length;

   function Parent_Of (Objects : Object_Row_Array; R : Big) return Maybe_Row is
     (if Big (Objects (R).Parent) < R then Big (Objects (R).Parent) else No_Row)
   with
     Pre  => Has_Row (Objects, R),
     Post => Parent_Of'Result < R;

   function Class_Of (Objects : Object_Row_Array; R : Big) return U16 is (Objects (R).Class_Code)
   with Pre => Has_Row (Objects, R);

   function In_Diagram (Objects : Object_Row_Array; R : Big) return Boolean is
     (Objects (R).Heap /= Code (Panel_Heap))
   with Pre => Has_Row (Objects, R);

   function Role_Of (Objects : Object_Row_Array; R : Big) return U8 is (Objects (R).Role)
   with Pre => Has_Row (Objects, R);

   function Label_In (Pool : Byte_Array; S : Span) return Boolean is (Pool'First = 0
     and then Fits (Pool'Length, Big (S.First), Big (S.Len)));

   function Trimmed (Pool : Byte_Array; S : Span) return Span with
     Pre  => Pool'First = 0,
     Post => Label_In (Pool, Trimmed'Result);

   function Trimmed_Label (Pool : Byte_Array; Objects : Object_Row_Array; R : Big) return Span is
     (Trimmed (Pool, Objects (R).Label))
   with
     Pre  => Has_Row (Objects, R) and then Pool'First = 0,
     Post => Label_In (Pool, Trimmed_Label'Result);

   function Bounds_Of (Objects : Object_Row_Array; R : Big) return Maybe_Rect is
     ((Known => Objects (R).Has_Bounds /= 0,
       Box   => (Left => Objects (R).Left, Top => Objects (R).Top, Right => Objects (R).Right,
                 Bottom => Objects (R).Bottom)))
   with Pre => Has_Row (Objects, R);

end Lw.Graph_Query;
