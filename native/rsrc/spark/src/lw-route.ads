with Lw.Graph_Work; use Lw.Graph_Work;
with Lw.Geometry;   use Lw.Geometry;

package Lw.Route with
  Pure,
  Always_Terminates
is

   Max_Points : constant := 256;
   Max_Point_Count : constant := 2 ** 8 - 1;
   Max_Branch_Runs : constant := Max_Point_Count - 1;

   subtype Point_Slot is Big range 0 .. Max_Points - 1;
   subtype Point_Count is Big range 0 .. Max_Points;
   subtype Run_Length is I32 range 0 .. 16#ffff#;
   subtype Unit is I32 range -1 .. 1;

   type Direction is (Up, Left, Down, Right);

   function Dx (D : Direction) return Unit is (case D is when Left => -1, when Right => 1, when others => 0);

   function Dy (D : Direction) return Unit is (case D is when Up => -1, when Down => 1, when others => 0);

   function Horizontal (D : Direction) return Boolean is (D in Left | Right);

   function Reverse_Of (D : Direction) return Direction is
     (case D is when Up => Down, when Down => Up, when Left => Right, when Right => Left);

   type Length_Array is array (Point_Slot) of Run_Length;
   type Sign_Array is array (Point_Slot) of Unit;
   type Mode_Array is array (Point_Slot) of U8;

   type Two is record
      Points    : Big;
      Has_Dir   : Boolean;
      Dir       : Direction;
      Lengths   : Length_Array;
      Signs     : Sign_Array;
      N_Lengths : Point_Count;
      N_Signs   : Point_Count;
   end record;

   type Branch is record
      Points    : Big;
      Modes     : Mode_Array;
      N_Modes   : Point_Count;
      Lengths   : Length_Array;
      N_Lengths : Point_Count;
   end record;

   procedure Decode_Two (Src : Byte_Array; At_Byte : Big; Len : Big; R : out Two; Ok : out Boolean) with
     Pre => Src'First = 0 and then Fits (Src'Length, At_Byte, Len);

   procedure Decode_Branch (Src : Byte_Array; At_Byte : Big; Len : Big; R : out Branch; Ok : out Boolean) with
     Pre => Src'First = 0 and then Fits (Src'Length, At_Byte, Len);

   Max_Bends : constant := Max_Points + 2;

   subtype Bend_Count is Big range 0 .. Max_Bends;

   type Point_Array is array (Big range <>) of Point;

   type Bends is record
      Points             : Point_Array (0 .. Max_Bends - 1);
      N                  : Bend_Count;
      Dir                : Direction;
      Closing_Horizontal : Boolean;
      Closing_Sign       : Unit;
      Closing_Step       : Maybe_Point;
      Head_Slack         : Maybe_Point;
      On_Face            : End_Faces;
   end record;

   function Blank_Bends return Bends is
     ((Points => [others => (0, 0)], N => 0, Dir => Right, Closing_Horizontal => False, Closing_Sign => 0,
       Closing_Step => No_Point, Head_Slack => No_Point, On_Face => [others => False]));

   procedure Walk_Bends (R : Two; Origin : Point; Out_B : in out Bends; Ok : out Boolean) with
     Post => (if Ok then Out_B.N >= 1);

   procedure Closed (R : Two; Start : Maybe_Point; Destination : Maybe_Point; Out_B : in out Bends; Ok : out Boolean)
   with
     Post => (if Ok then Out_B.N >= 1);

   procedure Walk_Anchored
     (R : Two; Anchor : Point; Anchored : Natural; Far : Rect; Out_B : in out Bends; Ok : out Boolean)
   with
     Post => (if Ok then Out_B.N >= 1);

   type Shape is (No_Shape, Cross, Down_Right, Up_Right, Up_Down, Origin);

   function Code (S : Shape) return U16 is (U16 (Shape'Pos (S)));

   Max_Tree : constant := 2 * Max_Points + 2;

   subtype Tree_Count is Big range 0 .. Max_Tree;

   type Start_Array is array (Big range 0 .. Max_Points) of Tree_Count;
   type Owner_Array is array (Big range 0 .. Max_Points) of U16;
   type Shape_Array is array (Point_Slot) of Shape;

   type Tree is record
      Points      : Point_Array (0 .. Max_Tree - 1);
      N           : Tree_Count;
      Run_Starts  : Start_Array;
      Runs        : Big range 0 .. Max_Points + 1;
      Owner       : Owner_Array;
      Junctions   : Point_Array (Point_Slot);
      Kinds       : Shape_Array;
      N_Junctions : Point_Count;
   end record;

   function Blank_Tree return Tree is
     ((Points => [others => (0, 0)], N => 0, Run_Starts => [others => 0], Runs => 0, Owner => [others => 0],
       Junctions => [others => (0, 0)], Kinds => [others => No_Shape], N_Junctions => 0));

   procedure Walk_Branch (R : Branch; Start : Point; T : in out Tree);

   function Run_First (T : Tree; K : Big) return Tree_Count is (T.Run_Starts (K))
   with Pre => K in 0 .. Max_Points;

   function Run_Stop (T : Tree; K : Big) return Tree_Count is
     (if K + 1 < T.Runs then T.Run_Starts (K + 1) else T.N)
   with Pre => K in 0 .. Max_Points;

   function Leaf (T : Tree; K : Big) return Point is
     (if Run_Stop (T, K) > 0 then T.Points (Run_Stop (T, K) - 1) else (0, 0))
   with Pre => K in 0 .. Max_Points;

   function Shape_At (T : Tree; P : Point) return Shape;

end Lw.Route;
