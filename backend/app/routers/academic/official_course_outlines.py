

import re


def normalise(value):
    return re.sub(r"[^a-z0-9]+", "", str(value or "").casefold())


OUTLINES = (
    {
        "universities": ("Tunku Abdul Rahman University of Management and Technology", "TAR UMT", "TARUMT", "Tunku Abdul Rahman University of Management and Technology (TAR UMT)"),
        "programmes": (
            "Bachelor in Information Technology (Honours) (Software Systems Development)",
            "Bachelor of Information Technology (Honours) in Software Systems Development",
            "Bachelor of Information Technology (Honours) in Software System Development",
            "Bachelor of Information Technology (Honours) (Software Systems Development)",
            "Software Systems Development", "Software System Development",
            "Information Technology (Software Systems Development)",
            "Information Technology (Software System Development)",
            "Information Technology (Honours) (Software Systems Development)",
            "Information Technology (Hons) (Software Systems Development)",
            "Information Technology in Software Systems Development",
        ),
        "source": "https://focs.tarc.edu.my/programmes/bachelor-degree/bachelor-in-information-technology-honours-software-systems-development",
        "courses": (
            "Problem Solving and Programming", "Database Management",
            "Computer Organisation and Architecture", "IT Fundamentals", "Discrete Structures",
            "Systems Analysis and Design", "Fundamentals of Computer Networks", "Operating Systems",
            "Object-Oriented Programming", "Human Computer Interaction", "Web-Based Integrated Systems",
            "Object-Oriented Analysis and Design", "Software Engineering", "Data Structures and Algorithms",
            "Introduction to Internet Security", "Information Technology Infrastructure",
            "Switching and Routing Technologies", "Web and Mobile Systems", "Artificial Intelligence",
            "Software Quality Assurance and Testing", "Advanced Database Management", "Mobile Application Development",
            "Enterprise Networking", "Internet of Things", "Software Project Management", "Integrative Programming",
            "Cloud Computing", "Project I", "Project II", "Industrial Training",
            "English for Tertiary Studies", "Academic English", "English for Career Preparation",
        ),
    },
    {
        "universities": ("Xiamen University Malaysia", "XMUM", "Xiamen University Malaysia (XMUM)"),
        "programmes": ("Bachelor of Engineering in Software Engineering (Honours)", "Bachelor of Engineering in Software Engineering (Hons)", "Bachelor of Engineering (Honours) in Software Engineering"),
        "source": "https://www.xmu.edu.my/courses/bachelor-engineering-software-engineering-honours",
        "courses": (
            "Discrete Mathematics B", "Computer Fundamentals", "C and C++ Programming",
            "Principles of Information Systems", "Data Structure", "Introduction of Software Engineering",
            "Computer Architecture", "Fundamentals of Network Technology", "Operating Systems", "Database",
            "Principles of Artificial Intelligence", "Software Requirement Engineering", "Algorithm Analysis and Design",
            "Object Oriented Modeling", "Software Quality Engineering", "Advanced Software Engineering",
            "Human Computer Interaction", "Computer Graphics", "Programming Elective II (1)",
            "Python and Tensorflow Programming", "Software Verification and Validation", "Software Project Management",
            "Fundamental Research in Academic Project", "Software Architecture and Design Patterns", "Information Security",
            "Introduction of Cloud Computing", "Embedded System", "Digital Media Technology", "Game Design and Development",
            "Programming Elective II (2)", "Mobile Application System Design", "Distributed Systems",
            "Software Engineering Academic Project", "Industrial Training", "Programming Elective II (3)",
            "Data Mining", "Technology and Application of Internet of Things", "Big Data Analytics",
            "Virtual Reality Technology and Application",
        ),
    },
)


def outline_courses(university_name, programme_name):
    for outline in OUTLINES:
        if (normalise(university_name) in {normalise(x) for x in outline["universities"]}
                and normalise(programme_name) in {normalise(x) for x in outline["programmes"]}):
            return [{"CourseID": None, "CourseCode": None, "CourseName": name,
                     "CreditHours": None, "CourseType": None, "SourceURL": outline["source"],
                     "RequiresCourseDetails": True} for name in outline["courses"]]
    return []
