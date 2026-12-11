with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Graph_Work;  use Lw.Graph_Work;
with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Geometry;    use Lw.Geometry;
with Lw.Route;       use Lw.Route;
with Lw.Wire_Work;   use Lw.Wire_Work;
with Lw.Attach;

package Lw.Wire_Fit with
  Pure,
  Always_Terminates
is

   subtype End_Slot is Big range 0 .. Max_Ends - 1;
   subtype End_Count is Big range 0 .. Max_Ends;

   type Row_List is array (End_Slot) of Maybe_Row;
   type Rect_List is array (End_Slot) of Maybe_Rect;
   type Point_List is array (End_Slot) of Maybe_Point;

   type Ends is record
      N      : End_Count;
      Rows   : Row_List;
      Rect   : Rect_List;
      Point  : Point_List;
      Alt    : Point_List;
      Strip  : Point_List;
      Anchor : Rect_List;
   end record;

   function Blank_Ends return Ends is
     ((N => 0, Rows => [others => No_Row], Rect => [others => No_Rect], Point => [others => No_Point],
       Alt => [others => No_Point], Strip => [others => No_Point], Anchor => [others => No_Rect]));

   function Attached (Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array; Attach_Of : U32_Array)
      return Boolean
   is (Attach_Of'First = 0 and then Pool'First = 0 and then Lw.Attach.Indexed (Objects, Facts, Attach_Of));

   function Safe (Objects : Object_Row_Array; R : Maybe_Row) return Maybe_Row is
     (if R < Objects'Length then R else No_Row)
   with Post => Safe'Result < Objects'Length;

   End_Candidates : constant := 3;
   Max_Tried : constant := Max_Branch_Runs * End_Candidates;

   subtype Set_Room is Big range 0 .. Max_Tried;
   subtype Set_Slot is Big range 0 .. Max_Tried - 1;

   type Set_Points is array (Set_Slot) of Point;
   type Set_Counts is array (Set_Slot) of Natural;

   type Multiset is record
      Points : Set_Points;
      Counts : Set_Counts;
      Room   : Set_Room;
      N      : Set_Room;
   end record with
     Predicate => N <= Room;

   function Empty_Set (Room : Set_Room) return Multiset is
     ((Points => [others => (0, 0)], Counts => [others => 0], Room => Room, N => 0));

   procedure Add_Point (M : in out Multiset; P : Point; Times : Natural; Added : out Boolean) with
     Post => M.Room = M.Room'Old;

   function Has (M : Multiset; P : Point) return Boolean;

   procedure Reverse_Solved (R : Branch; E : Ends; T : in out Tree; Result : out Fidelity);

   procedure Fill
     (Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array; Attach_Of : U32_Array; Predates : Boolean;
      E    : in out Ends)
   with
     Pre  => Pool'First = 0 and then Attach_Of'First = 0 and then Attached (Pool, Objects, Facts, Attach_Of),
     Post => E.N = E.N'Old;

   procedure Two_Points
     (Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array; Attach_Of : U32_Array; Predates : Boolean;
      R    : Two; E : Ends; Out_B : in out Bends; Result : out Fidelity)
   with
     Pre  => Pool'First = 0 and then Attach_Of'First = 0 and then Attached (Pool, Objects, Facts, Attach_Of),
     Post => (if Result /= No_Fidelity then Out_B.N >= 1);

   procedure Closes_On_Measured_Axis
     (Objects : Object_Row_Array; Facts : Facts_Array; R : Two; E : Ends; Out_B : in out Bends; Ok : out Boolean)
   with
     Pre  => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length,
     Post => (if Ok then Out_B.N >= 1);

   procedure Fit_Tree
     (Objects : Object_Row_Array; Facts : Facts_Array; Predates : Boolean; R : Branch; E : Ends; T : in out Tree;
      Head_Walk : out Boolean; Result : out Fidelity)
   with
     Pre => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length;

end Lw.Wire_Fit;
