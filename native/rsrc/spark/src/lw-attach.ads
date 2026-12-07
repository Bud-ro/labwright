with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Graph_Work;  use Lw.Graph_Work;
with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Graph_Refs;  use Lw.Graph_Refs;
with Lw.Geometry;    use Lw.Geometry;

package Lw.Attach with
  Pure,
  Always_Terminates
is

   Ambiguous : constant U32 := None - 1;

   function Indexed (Objects : Object_Row_Array; Facts : Facts_Array; Terminal_Of : U32_Array) return Boolean
   is (Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then Terminal_Of'First = 0 and then Terminal_Of'Length = Objects'Length);

   function Mapped (Objects : Object_Row_Array; Terminal_Of : U32_Array) return Boolean is
     (Objects'First = 0 and then Terminal_Of'First = 0 and then Terminal_Of'Length = Objects'Length);

   procedure Build
     (Objects     : Object_Row_Array;
      Facts       : Facts_Array;
      Ref_Rows    : U32_Array;
      References  : Reference_Row_Array;
      Key         : U64_Array;
      Order       : U32_Array;
      Terminal_Of : out U32_Array;
      Dco_Of      : out U32_Array)
   with
     Pre => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Terminal_Of'First = 0
       and then Terminal_Of'Length = Objects'Length and then Dco_Of'First = 0 and then Dco_Of'Length = Objects'Length;

   function Bounds (Objects : Object_Row_Array; R : Maybe_Row) return Maybe_Rect with
     Pre => Objects'First = 0 and then R < Objects'Length;

   function Bounded_Owner (Objects : Object_Row_Array; R : Maybe_Row) return Maybe_Row with
     Pre  => Objects'First = 0 and then R < Objects'Length,
     Post => Bounded_Owner'Result < Objects'Length;

   function Owner_Bounds (Objects : Object_Row_Array; R : Maybe_Row) return Maybe_Rect with
     Pre => Objects'First = 0 and then R < Objects'Length;

   function Body_Of (Pool : Byte_Array; Objects : Object_Row_Array; R : Big) return Maybe_Rect with
     Pre => Has_Row (Objects, R) and then Pool'First = 0;

   function Endpoint_Terminal (Objects : Object_Row_Array; Terminal_Of : U32_Array; E : Maybe_Row) return Maybe_Row
   with
     Pre  => Objects'First = 0 and then Terminal_Of'First = 0 and then Terminal_Of'Length = Objects'Length
       and then E < Objects'Length,
     Post => Endpoint_Terminal'Result < Objects'Length;

   function Endpoint_Constant (Objects : Object_Row_Array; E : Maybe_Row) return Maybe_Row with
     Pre  => Objects'First = 0 and then E < Objects'Length,
     Post => Endpoint_Constant'Result < Objects'Length;

   function Constant_Bounds
     (Pool : Byte_Array; Objects : Object_Row_Array; Predates : Boolean; E : Maybe_Row) return Maybe_Rect
   with
     Pre => Objects'First = 0 and then Pool'First = 0 and then E < Objects'Length;

   function Constant_Element_Bounds (Objects : Object_Row_Array; Predates : Boolean; E : Maybe_Row) return Maybe_Rect
   with
     Pre => Objects'First = 0 and then E < Objects'Length;

   function Terminal_Bounds
     (Objects : Object_Row_Array; Facts : Facts_Array; Terminal_Of : U32_Array; Predates : Boolean;
      E       : Maybe_Row) return Maybe_Rect
   with
     Pre => Terminal_Of'First = 0 and then Indexed (Objects, Facts, Terminal_Of) and then E < Objects'Length;

   type Dco_Child is record
      Known    : Boolean;
      Centre   : Point;
      Wide_Row : Boolean;
      Box      : Rect;
   end record;

   function Dco_Child_Of
     (Objects : Object_Row_Array; Facts : Facts_Array; Predates : Boolean; E : Maybe_Row) return Dco_Child
   with
     Pre => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then E < Objects'Length;

   function Attach_Rect
     (Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array; Terminal_Of : U32_Array;
      Predates : Boolean; E : Maybe_Row) return Maybe_Rect
   with
     Pre => Terminal_Of'First = 0 and then Indexed (Objects, Facts, Terminal_Of) and then Pool'First = 0 and then E < Objects'Length;

   function Point_From
     (Objects : Object_Row_Array; Terminal_Of : U32_Array; Predates : Boolean;
      Rect_Of : Maybe_Rect; E : Maybe_Row) return Maybe_Point
   with
     Pre => Terminal_Of'First = 0 and then Mapped (Objects, Terminal_Of) and then E < Objects'Length;

   function Strip_Target
     (Objects : Object_Row_Array; Terminal_Of : U32_Array; E : Maybe_Row;
      Rect_Of : Maybe_Rect; At_Point : Maybe_Point) return Maybe_Point
   with
     Pre => Terminal_Of'First = 0 and then Mapped (Objects, Terminal_Of) and then E < Objects'Length;

   function Anchor
     (Pool : Byte_Array; Objects : Object_Row_Array; Predates : Boolean; E : Maybe_Row) return Maybe_Rect
   with
     Pre => Objects'First = 0 and then Pool'First = 0 and then E < Objects'Length;

   function Exact_Attach
     (Pool : Byte_Array; Objects : Object_Row_Array; Terminal_Of : U32_Array;
      Predates : Boolean; E : Maybe_Row) return Boolean
   with
     Pre => Terminal_Of'First = 0 and then Mapped (Objects, Terminal_Of) and then Pool'First = 0 and then E < Objects'Length;

   type Partial is record
      Known  : Boolean;
      Has_X  : Boolean;
      Has_Y  : Boolean;
      X      : I32;
      Y      : I32;
   end record;

   function Primitive_Terminal (Objects : Object_Row_Array; Facts : Facts_Array; E : Maybe_Row) return Partial with
     Pre => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then E < Objects'Length;

   function Primitive_Attach (Objects : Object_Row_Array; Facts : Facts_Array; E : Maybe_Row) return Maybe_Point with
     Pre => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then E < Objects'Length;

end Lw.Attach;
